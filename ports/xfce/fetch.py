"""Populate a private build sysroot. Never install APKs or run their scripts."""
import concurrent.futures
import hashlib
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

port = Path(__file__).resolve().parent
build = port.parents[1] / 'build/xfce'


def fetch(entry):
    digest, url = entry.split()
    directory = build / 'packages/x86_64' if url.endswith('.apk') else build
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / url.rsplit('/', 1)[1]
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=directory) as tmp:
            download = Path(tmp) / 'download'
            subprocess.run(['curl', '-fsSL', '--retry', '3', '--retry-all-errors',
                            '--proto', '=https', url, '-o', download], check=True)
            if hashlib.sha256(download.read_bytes()).hexdigest() != digest:
                raise ValueError(f'checksum mismatch for {url}')
            download.replace(target)
    elif hashlib.sha256(target.read_bytes()).hexdigest() != digest:
        raise ValueError(f'corrupt cache entry {target}')
    return target


def main():
    entries = (port / 'sources').read_text().splitlines()
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        archives = list(pool.map(fetch, entries))
    with tempfile.TemporaryDirectory(dir=build) as tmp:
        root = Path(tmp) / 'sysroot'
        for archive in archives:
            if archive.suffix != '.apk':
                continue
            # APK v2 concatenates signature, metadata and data tar streams.
            with tarfile.open(archive, ignore_zeros=True) as tar:
                for item in tar:
                    if not item.name.startswith(('etc/', 'lib/', 'usr/')):
                        continue
                    if item.issym() and item.linkname.startswith('/'):
                        continue
                    tar.extract(item, root, filter='data')
        target = build / 'sysroot'
        if target.exists():
            shutil.rmtree(target)
        root.rename(target)


if __name__ == '__main__':
    main()
