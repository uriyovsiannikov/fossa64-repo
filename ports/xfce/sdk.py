"""Cross-build upstream releases with the OS compiler and a private sysroot."""
import os
from pathlib import Path
import shlex
import shutil
import subprocess

port = Path(__file__).resolve().parent
build = port.parents[1] / 'build/xfce'
musl = Path(os.environ['FOSSA64_SRC']) / 'src/build/musl/sysroot'
cc = str(musl / 'bin/musl-gcc')
jobs = os.environ.get('JOBS', '8')
machine = subprocess.check_output(['gcc', '-dumpmachine'], text=True).strip()
# Use libtool's ELF/musl conventions, with Fossa64 startup objects and headers.
host = 'x86_64-unknown-linux-musl'


class SDK:
    def __init__(self, tmp):
        self.tmp = tmp
        self.tools = tmp / 'tools/bin'
        self.tools.mkdir(parents=True)
        self.root = tmp / 'root'
        self.usr = self.root / 'usr'
        self.lib = self.usr / 'lib'
        self.lib.mkdir(parents=True)
        self.cpp = self.tools / 'fossa-c++'
        self.includes = [f'-I{self.usr}/include', '-U__linux__', '-Ulinux', '-U__linux',
                         f'-ffile-prefix-map={tmp}=.', f'-ffile-prefix-map={musl}=/usr']
        self.link = [f'-L{musl}/lib', f'-L{self.lib}', os.environ['XFCE_LOADER_FLAG'],
                     f'-Wl,--sysroot={self.root},--allow-shlib-undefined,-rpath-link,{self.lib}']
        self.pc = [f'{self.lib}/pkgconfig', f'{self.usr}/share/pkgconfig']
        self.native = dict(os.environ, LC_ALL='C', PATH=f"{self.tools}:{os.environ['PATH']}")
        # Keep host generators separate from target headers and libraries.
        for key in ('MAKEFLAGS', 'MFLAGS', 'CC', 'CXX', 'CPP', 'CFLAGS', 'CXXFLAGS',
                    'CPPFLAGS', 'LDFLAGS', 'PKG_CONFIG_PATH', 'PKG_CONFIG_LIBDIR',
                    'PKG_CONFIG_SYSROOT_DIR', 'LD_LIBRARY_PATH', 'LIBRARY_PATH',
                    'C_INCLUDE_PATH', 'CPLUS_INCLUDE_PATH', 'CPATH', 'REALGCC'):
            self.native.pop(key, None)
        self.cross = dict(self.native, CC=cc, CXX=str(self.cpp), CPPFLAGS=' '.join(self.includes),
                          CFLAGS='-O2 -fPIC -std=gnu17', CXXFLAGS='-O2 -fPIC', LDFLAGS=' '.join(self.link),
                          CC_FOR_BUILD='gcc', CFLAGS_FOR_BUILD='-O2 -std=gnu17', AR='ar',
                          RANLIB='ranlib', STRIP='strip', PKG_CONFIG='pkg-config',
                          PKG_CONFIG_SYSROOT_DIR=str(self.root), PKG_CONFIG_LIBDIR=':'.join(self.pc))
        self.ini = tmp / 'cross.ini'
        self.ini.write_text(f"""[binaries]
c = '{cc}'
cpp = '{self.cpp}'
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'
[host_machine]
system = 'fossa64'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
[properties]
needs_exe_wrapper = true
sys_root = '{self.root}'
pkg_config_libdir = {self.pc}
[built-in options]
c_std = 'gnu17'
c_args = {self.includes}
cpp_args = {self.includes}
c_link_args = {self.link}
cpp_link_args = {self.link}
""")

    def build(self, name, archive, recipe):
        print(f'XFCE: building {archive.name}', flush=True)
        log = build / 'logs' / f'{name}.log'
        log.parent.mkdir(exist_ok=True)
        with log.open('w') as stream:
            package = Package(self, stream, name)
            try:
                package.unpack(archive)
                recipe(package)
            except subprocess.CalledProcessError:
                print(log.read_text(errors='replace')[-2400:], flush=True)
                raise RuntimeError(f'failed to build {name}, see {log}') from None
        # A libtool archive from a DESTDIR install refers to build or host paths.
        for la in self.lib.rglob('*.la'):
            la.unlink()
        docs = self.usr / 'share/doc/xfce' / name
        for pattern in ('COPYING*', 'LICENSE*', 'LICENCE*', 'COPYRIGHT*'):
            for notice in package.src.glob(pattern):
                if notice.is_file():
                    docs.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(notice, docs / notice.name)
        shutil.rmtree(package.src)


class Package:
    def __init__(self, sdk, stream, name):
        self.sdk = sdk
        self.log = stream
        self.src = sdk.tmp / name
        self.src.mkdir()
        self.env = sdk.cross.copy()

    def run(self, args, cwd=None, env=None):
        args = list(map(str, args))
        print('+', shlex.join(args), file=self.log, flush=True)
        subprocess.run(args, cwd=cwd or self.src, env=self.env if env is None else env,
                       stdout=self.log, stderr=subprocess.STDOUT, check=True)

    def unpack(self, archive):
        args = ['tar', 'xf', archive, '--strip-components=1']
        if self.src.name == 'gcc':
            # Standalone libstdc++ uses the thread headers and version files.
            # Keep its own testsuite/Makefile.in for config.status.
            args.extend(['--exclude=*/gcc/testsuite', '--exclude=*/libgo', '--exclude=*/libjava'])
        self.run(args)

    def replace(self, name, old, new):
        path = self.src / name
        text = path.read_text()
        if text.count(old) != 1:
            raise ValueError(f'unexpected source in {path}')
        path.write_text(text.replace(old, new))

    def autotools(self, options='', make_args=(), **extra):
        self.env.update(extra)
        self.run(['./configure', '--prefix=/usr', '--libdir=/usr/lib', '--sysconfdir=/usr/etc',
                  '--libexecdir=/usr/lib', f'--build={machine}', f'--host={host}',
                  f'--with-sysroot={self.sdk.root}', '--disable-static', *options.split()])
        self.make(*make_args)

    def make(self, *args, cwd=None, target='install'):
        self.run(['make', '-j' + jobs, *args], cwd)
        self.run(['make', f'DESTDIR={self.sdk.root}', *args, target], cwd)

    def meson(self, options=''):
        self.run(['meson', 'setup', '--cross-file', self.sdk.ini, '--prefix=/usr',
                  '--libdir=lib', '--sysconfdir=/usr/etc', '--libexecdir=lib',
                  '--buildtype=release', '--wrap-mode=nodownload', *options.split(), 'obj'],
                 env=self.sdk.native)
        self.run(['ninja', '-C', 'obj', '-j' + jobs], env=self.sdk.native)
        self.run(['meson', 'install', '-C', 'obj', '--destdir', self.sdk.root, '--strip', '--no-rebuild'],
                 env=self.sdk.native)

    def cmake(self, options=''):
        self.run(['cmake', '-S', '.', '-B', 'obj', '-G', 'Ninja', '-DCMAKE_SYSTEM_NAME=Linux',
                  '-DCMAKE_SYSTEM_PROCESSOR=x86_64', '-DCMAKE_INSTALL_PREFIX=/usr',
                  '-DCMAKE_INSTALL_LIBDIR=lib', '-DCMAKE_BUILD_TYPE=Release',
                  f'-DCMAKE_FIND_ROOT_PATH={self.sdk.root};{musl}', '-DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER',
                  '-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY', '-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY',
                  '-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY', '-DCMAKE_SKIP_RPATH=ON', *options.split()])
        self.run(['ninja', '-C', 'obj', '-j' + jobs])
        self.run(['cmake', '--install', 'obj', '--strip'], env=dict(self.env, DESTDIR=str(self.sdk.root)))
