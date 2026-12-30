"""Cross-build one standalone application with the Fossa64 desktop SDK."""
import os
from pathlib import Path
import runpy
import shlex
import shutil
import subprocess
import sys
import tempfile

repo = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(repo / 'ports/xfce/fossa64'))
from sdk import SDK, Package, cc, copy_source, jobs, musl


class App(Package):
    def __init__(self, tmp, name, version, log):
        self.sdk = SDK(tmp)
        self.log = log
        self.name = name
        self.version = version
        self.port = repo / 'ports' / name
        self.tree = tmp / 'stage'
        self.src = tmp / name
        self.env = self.sdk.cross.copy()
        self.env['LDFLAGS'] += ' -Wl,-rpath-link,' + str(self.sdk.lib)
        shutil.copytree(repo / 'build/xfce/core', self.sdk.root, symlinks=True, dirs_exist_ok=True)
        copy_source(self.port / 'upstream', self.src)
        for dep in (self.port / 'deps').glob('*'):
            copy_source(dep, tmp / dep.name)

    def put(self, dest, source):
        target = self.tree / 'usr' / dest
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        return target

    def binary(self, dest, source=None):
        target = self.put(dest, source or self.sdk.usr / dest)
        target.chmod(0o755)
        self.run(['strip', '--strip-unneeded', target])
        elf = subprocess.check_output(['readelf', '-ldW', target], text=True, env=self.sdk.native)
        if dest.startswith('bin/') and '[Requesting program interpreter: /usr/lib/ld-fossa64.so.1]' not in elf:
            raise ValueError(f'wrong interpreter for {target}')
        if '(RPATH)' in elf or '(RUNPATH)' in elf:
            raise ValueError(f'unexpected search path in {target}')

    def gtk(self, sources, *flags):
        gtk = subprocess.check_output(['pkg-config', '--cflags', '--libs', 'gtk+-3.0'],
                                      env=self.env, text=True)
        self.run([cc, *shlex.split(self.env['CPPFLAGS']), *shlex.split(self.env['CFLAGS']),
                  '-I.', '-Isrc', '-DHAVE_CONFIG_H', '-Wno-deprecated-declarations',
                  '-Wl,--export-dynamic', *flags, *sources, *shlex.split(gtk),
                  *shlex.split(self.env['LDFLAGS']), '-lm', '-o', self.name])
        self.binary('bin/' + self.name, self.src / self.name)

    def package(self):
        runpy.run_path(str(self.port / 'build.py'))['build'](self)
        for file in ('COPYING', 'AUTHORS'):
            if (self.src / file).is_file():
                self.put(f'share/doc/{self.name}/{file}', self.src / file)
        self.put(f'share/doc/{self.name}/sources', self.port / 'sources')


if __name__ == '__main__':
    name, version = sys.argv[1:]
    out = repo / 'build' / name
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as work, (out / 'build.log').open('w') as log:
        app = App(Path(work), name, version, log)
        app.package()
        if (out / 'stage').exists():
            (out / 'stage').rename(Path(work) / 'old')
        app.tree.rename(out / 'stage')
