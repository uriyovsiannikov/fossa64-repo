"""Populate a new desktop SDK in dependency order, solely from pinned sources."""
from pathlib import Path
import tempfile

import cxx
from sdk import SDK, build, jobs, port

autotools = {
    'libffi': '--disable-docs --disable-exec-static-tramp',
    'expat': '--without-docbook --without-xmlwf --without-tests --without-examples',
    'pcre2': '--enable-unicode --disable-jit --disable-pcre2test-libreadline --disable-pcre2grep-callout',
    'libmd': '',
    'libpng': '--disable-tools --disable-tests',
    'freetype': '--without-bzip2 --without-harfbuzz --without-brotli --with-zlib=yes --with-png=yes',
    # The target does not have the BSD fstatfs filesystem name fields.
    'fontconfig': '--disable-docs --disable-cache-build ac_cv_func_fstatfs=no',
    'tiff': ('--disable-tools --disable-tests --disable-contrib --disable-docs --disable-cxx '
             '--disable-webp --disable-zstd --disable-lzma --disable-jbig'),
    'libxml2': '--without-python --without-lzma --without-icu --without-ftp --without-http',
}

meson = {
    'fribidi': '-Ddocs=false -Dtests=false',
    'pixman': '-Dtests=disabled -Ddemos=disabled -Dgtk=disabled',
}


def configure(pkg):
    name = pkg.src.name
    if name in autotools:
        pkg.autotools(autotools[name])
    elif name in meson:
        pkg.meson(meson[name])
    elif name == 'libunwind':
        cxx.libunwind(pkg)
    elif name == 'gcc':
        cxx.libstdcxx(pkg)
    elif name == 'gperf':
        # The fontconfig generator runs on the build host.
        pkg.env = dict(pkg.sdk.native, CFLAGS='-O2 -std=gnu17', CXXFLAGS='-O2 -std=gnu++17')
        pkg.run(['./configure', f'--prefix={pkg.sdk.tools.parent}'])
        pkg.run(['make', '-j' + jobs])
        pkg.run(['make', 'install'])
    elif name == 'zlib':
        pkg.run(['./configure', '--prefix=/usr', '--shared'])
        pkg.make()
    elif name == 'libjpeg-turbo':
        pkg.cmake('-DENABLE_STATIC=OFF -DWITH_JPEG8=ON -DWITH_SIMD=OFF -DWITH_TURBOJPEG=OFF')
    elif name == 'lz4':
        pkg.make('PREFIX=/usr', 'BUILD_STATIC=no', cwd=pkg.src / 'lib')
    else:
        raise ValueError(f'no recipe for {name}')


def main():
    with tempfile.TemporaryDirectory(dir=build) as temp:
        sdk = SDK(Path(temp))
        for line in (port / 'dependencies').read_text().splitlines():
            name, _, url = line.split()
            sdk.build(name, build / url.rsplit('/', 1)[1], configure)
        target = build / 'sysroot'
        if target.exists():
            target.rename(sdk.tmp / 'old')
        sdk.root.rename(target)


if __name__ == '__main__':
    main()
