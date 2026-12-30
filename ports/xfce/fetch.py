"""Fetch the pinned upstream archives for the desktop and its dependencies."""
import concurrent.futures
import hashlib
from pathlib import Path
import subprocess
import tempfile

port = Path(__file__).resolve().parent
build = port.parents[1] / 'build/xfce'


def verify(path, digest):
    with path.open('rb') as stream:
        if hashlib.file_digest(stream, 'sha256').hexdigest() != digest:
            raise ValueError(f'checksum mismatch for {path.name}')


def fetch(entry):
    digest, url = entry
    name = url.rsplit('/', 1)[1]
    if not name.endswith(('.tar.gz', '.tar.xz', '.tar.bz2')):
        raise ValueError(f'unexpected archive type for {url}')
    target = build / name
    if target.exists():
        verify(target, digest)
        return
    with tempfile.TemporaryDirectory(dir=build) as temp:
        download = Path(temp) / name
        subprocess.run(['curl', '-fsSL', '--retry', '3', '--retry-all-errors',
                        '--proto', '=https', '--proto-redir', '=https', url, '-o', download], check=True)
        verify(download, digest)
        download.replace(target)


def main():
    entries = [line.split() for line in (port / 'sources').read_text().splitlines()]
    for line in (port / 'dependencies').read_text().splitlines():
        _, digest, url = line.split()
        entries.append((digest, url))
    names = {url.rsplit('/', 1)[1] for _, url in entries}
    if len(names) != len(entries):
        raise ValueError('duplicate Xfce archive filename')
    build.mkdir(parents=True, exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        list(pool.map(fetch, entries))


if __name__ == '__main__':
    main()
