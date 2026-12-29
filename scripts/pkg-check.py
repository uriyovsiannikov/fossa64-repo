"""Integration checks for the native archive format, host client and server."""
from hashlib import sha256
import os
from pathlib import Path
import random
import struct
import subprocess
import tempfile

tools = Path('build/pkg').resolve()


def archive(name, paths, record=False):
    # Construct legacy v1 archives in arbitrary order, independent of pkg-build.
    header = struct.pack('<8sII64s32s192s', b'OSDB0001' if record else b'OSPKG001',
                         1 if record else 304 + len(paths) * 232, len(paths),
                         name.encode(), b'1', b'd' * 180)
    return header + b''.join(struct.pack('<192sII32s', path.encode(), 0o644, 0,
                                         sha256(b'').digest()) for path in paths)


def test(tmp):
    stage, root, repo = tmp / 'stage', tmp / 'root', tmp / '_pkges'
    repo.mkdir()
    root.mkdir()
    files = stage / 'usr/share/big'
    files.mkdir(parents=True)
    for i in range(1200):
        (files / str(i)).touch()
    with (files / 'data').open('wb') as f:
        f.truncate(65 * 1024 * 1024)
    package = repo / 'big-1.spkg'
    subprocess.run([tools / 'pkg-build', 'big', '1', stage, package], check=True)

    def pkg(*args, reject=None):
        proc = subprocess.run([tools / 'pkg-host', '-r', root, *args], capture_output=True,
                              text=True, env=dict(os.environ, SSL_CERT_FILE=str(tmp / 'cert.pem')))
        if reject is None:
            if proc.returncode:
                raise RuntimeError(proc.stderr)
        elif not proc.returncode or reject not in proc.stderr:
            raise RuntimeError(f'expected rejection {reject}: {proc.stderr}')
        return proc.stdout

    bad = tmp / 'bad.spkg'
    for paths in (['usr/a/b', 'usr/a-1', 'usr/a'], ['usr/a', 'usr/b', 'usr/a']):
        bad.write_bytes(archive('bad', paths))
        pkg('add', bad, reject='conflicting package paths')
    bad.write_bytes(archive('bad', ['usr/../bad']))
    pkg('add', bad, reject='unsafe package path')
    bad.write_bytes(archive('bad', ['usr/a'])[:-1] + b'x')
    pkg('add', bad, reject='SHA-256 mismatch')
    bad_count = bytearray(archive('bad', ['usr/a']))
    struct.pack_into('<I', bad_count, 12, 0xffffffff)
    bad.write_bytes(bad_count)
    pkg('add', bad, reject='invalid package file count')

    db = root / 'var/db/pkg'
    db.mkdir(parents=True)
    # Old databases can contain entries in arbitrary order. A dash sorts
    # before a slash in ASCII but must not separate parents from children.
    paths = [f'usr/share/test/{i}' for i in range(50000)]
    random.Random(420).shuffle(paths)
    legacy = db / 'legacy.db'
    legacy.write_bytes(archive('legacy', paths, record=True))
    for conflict in ('usr/share/test', 'usr/share/test/49999', 'usr/share/test/1000/child'):
        bad.write_bytes(archive('other', ['usr/share/test-1', conflict]))
        pkg('add', bad, reject='reserved by legacy')
    bad.write_bytes(archive('other', ['usr/share/test-1', 'usr/share/test/1000.txt']))
    pkg('add', bad)
    pkg('remove', 'other')
    legacy.unlink()

    # Cross the old 256-entry and 256 KiB limits.
    for i in range(1100):
        name = f'pkg{i:04}'
        paths = ['opt/' + name]
        (repo / (name + '-1.spkg')).write_bytes(archive(name, paths))
        (db / (name + '.db')).write_bytes(archive(name, paths, record=True))
    assert 'Installed packages (1100)' in pkg('list', '-i')
    bad.write_bytes(archive('other', ['opt/pkg1099/subpath']))
    pkg('add', bad, reject='reserved by pkg1099')

    # A sparse input beyond the v1 length field must fail before reading it.
    with (files / 'overflow').open('wb') as f:
        f.truncate(1 << 32)
    result = subprocess.run([tools / 'pkg-build', 'big', '1', stage, package],
                            capture_output=True, text=True)
    assert result.returncode and 'archive too large' in result.stderr

    cert, key = tmp / 'cert.pem', tmp / 'key.pem'
    subprocess.run(['openssl', 'req', '-new', '-x509', '-newkey', 'rsa:2048', '-nodes',
                    '-keyout', key, '-out', cert, '-days', '1', '-subj', '/CN=localhost',
                    '-addext', 'subjectAltName=DNS:localhost'], check=True, stderr=subprocess.PIPE)
    server = subprocess.Popen([tools / 'pkg-server', '--repo', tmp, '--bind', '127.0.0.1',
                               '--port', '0', '--cert', cert, '--key', key],
                              stdout=subprocess.PIPE, text=True)
    try:
        url = server.stdout.readline().split()[1].replace('127.0.0.1', 'localhost')
        pkg('repo', url)
        assert '1101 packages' in pkg('update')
        assert (root / 'var/cache/pkg/index').stat().st_size > 256 * 1024
        index = root / 'var/cache/pkg/index'
        original = index.read_bytes()
        first = original.splitlines(keepends=True)[1]
        index.write_bytes(original + first)
        pkg('add', 'big', reject='multiple versions')
        index.write_bytes(original.replace(first, first.replace(first.split(b'\t')[2],
                                                              b'4294967296', 1)))
        pkg('add', 'big', reject='invalid package size')
        index.write_bytes(original)
        assert '1201 files' in pkg('add', 'big')
        assert (root / 'usr/share/big/data').stat().st_size == 65 * 1024 * 1024
        assert 'Installed packages (1101)' in pkg('list', '-i')
        # A same-size edit at a block boundary must prevent removal.
        data = root / 'usr/share/big/data'
        with data.open('r+b') as f:
            f.seek(4096)
            f.write(b'x')
        pkg('remove', 'big', reject='modified file')
        assert data.exists() and (db / 'big.db').exists()
        with data.open('r+b') as f:
            f.seek(4096)
            f.write(b'\0')

        (files / 'overflow').unlink()
        (files / 'data').write_bytes(b'updated')
        package.unlink()
        subprocess.run([tools / 'pkg-build', 'big', '2', stage, repo / 'big-2.spkg'], check=True)
        assert 'Upgrading big 1 -> 2' in pkg('upgrade', 'big')
        assert data.read_bytes() == b'updated'
        pkg('remove', 'big')
        assert not (db / 'big.db').exists()
        assert not any((root / 'usr/share/big').glob('*'))
    finally:
        server.terminate()
        server.wait(timeout=10)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        test(Path(directory))
    print('PKG_PASS: large archive, repository, database, path conflicts, integrity and removal')
