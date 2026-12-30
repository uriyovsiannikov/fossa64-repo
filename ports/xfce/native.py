"""Populate a new desktop SDK in dependency order, solely from pinned sources."""
from pathlib import Path
import shutil
import tempfile

import cxx
from sdk import SDK, build, jobs, port

autotools = {
    'libcroco': '--disable-gtk-doc',
    'yaml': '',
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
    'xtrans': '',
    'libXau': '',
    'libXdmcp': '',
    'libX11': '--disable-specs --disable-malloc0returnsnull --disable-composecache ac_cv_lib_c_getpwuid_r=yes ac_cv_func_poll=yes',
    'libXext': '--disable-specs',
    'libICE': '--disable-docs',
    'libSM': '--without-libuuid --disable-docs',
    'libXt': '--disable-specs',
    'libXmu': '--disable-docs',
    'libxml2': '--without-python --without-lzma --without-icu --without-ftp --without-http',
}

for name in (
    'libXrender libXfixes libXcursor libXdamage libXcomposite libXi libXinerama libXrandr '
    'libXpresent libXres libXtst libxkbfile libfontenc libXfont2 libXft xcb-util libXxf86vm '
    'libXxf86dga iceauth xauth xprop xwininfo xkbcomp setxkbmap xrandr xdpyinfo'
).split():
    autotools[name] = '--disable-malloc0returnsnull --disable-specs --disable-docs'

meson = {
    'xkeyboard-config': '-Dnls=false',
    'glib': ('-Dselinux=disabled -Dxattr=false -Dlibmount=disabled -Dman=false -Dsysprof=disabled '
             '-Dtests=false -Dnls=disabled -Dlibelf=disabled -Dintrospection=disabled'),
    'dbus': ('-Dauto_features=disabled -Depoll=disabled -Dinotify=disabled '
             '-Dsystemd=disabled -Dmodular_tests=disabled'),
    'at-spi2-core': ('-Duse_systemd=false -Dgtk2_atk_adaptor=false -Dintrospection=disabled '
                     '-Ddbus_daemon=/usr/bin/dbus-daemon -Dx11=enabled'),
    'harfbuzz': ('-Dauto_features=disabled -Dglib=enabled -Dfreetype=enabled '
                 '-Dtests=disabled -Dutilities=disabled'),
    'cairo': ('-Dauto_features=disabled -Dpng=enabled -Dzlib=enabled -Dglib=enabled '
              '-Dfontconfig=enabled -Dfreetype=enabled -Dxlib=enabled -Dxcb=enabled'),
    'pango': ('-Dauto_features=disabled -Dbuild-testsuite=false -Dbuild-examples=false '
              '-Dfontconfig=enabled -Dfreetype=enabled -Dxft=enabled -Dcairo=enabled'),
    'libdisplay-info': '',
    'libepoxy': '-Degl=no -Dglx=yes -Dtests=false',
    'shared-mime-info': '-Dbuild-tests=false -Dbuild-tools=false -Dbuild-translations=false',
    'gdk-pixbuf': ('-Dauto_features=disabled -Dtiff=enabled -Dothers=enabled '
                   '-Dman=false -Dtests=false -Dinstalled_tests=false'),
    'gtk': ('-Dwayland_backend=false -Dwin32_backend=false -Dquartz_backend=false '
            '-Dprint_backends=file -Dcolord=no -Dintrospection=false -Ddemos=false '
            '-Dexamples=false -Dtests=false'),
    'libnotify': '-Dtests=false -Dintrospection=disabled -Dman=false -Dgtk_doc=false -Ddocbook_docs=disabled',
    'vte': ('-Dgtk4=false -Dgnutls=false -Dicu=false -Dglade=false '
            '-Dgir=false -Dvapi=false -D_systemd=false'),
    'libwnck': '-Dinstall_tools=false -Dintrospection=disabled -Dstartup_notification=enabled',
    'gsettings-desktop-schemas': '-Dintrospection=false',
    'fribidi': '-Ddocs=false -Dtests=false',
    'pixman': '-Dtests=disabled -Ddemos=disabled -Dgtk=disabled',
}


def configure(pkg):
    name = pkg.src.name
    if name == 'glib':
        pkg.run(['patch', '--batch', '-p1', '-i', port / 'glib.patch'])
    elif name == 'libdisplay-info':
        # The display vendor table must not depend on the host's /usr/share.
        shutil.copyfile(pkg.sdk.tmp / 'pnp.ids', pkg.src / 'pnp.ids')
        pkg.run(['patch', '--batch', '-p1', '-i', port / 'display.patch'])
    elif name == 'gtk':
        # pkgconf prefixes --variable=prefix with the build sysroot.
        pkg.replace('gtk/meson.build', "dependency('x11').get_variable(pkgconfig: 'prefix')",
                    "get_option('prefix')")
    elif name == 'vte':
        # The wait ABI encodes a fatal signal in the low bits. musl has
        # WTERMSIG but does not define the nonstandard W_EXITCODE macro.
        pkg.replace('src/widget.cc', 'W_EXITCODE(0, SIGKILL)', 'SIGKILL')
    if name in autotools:
        pkg.autotools(autotools[name])
    elif name in meson:
        pkg.meson(meson[name])
    elif name == 'xorgproto':
        pkg.autotools('--enable-legacy')
        shutil.copyfile(pkg.src / 'config.sub', pkg.sdk.tmp / 'config.sub')
    elif name == 'xcb-proto':
        pkg.autotools(PYTHON='python3')
    elif name == 'libxcb':
        # Generate the protocol bindings with the matching xcbgen release.
        python = next(pkg.sdk.lib.glob('python*/site-packages'))
        pkg.autotools('--disable-devel-docs --without-doxygen', PYTHONPATH=str(python))
    elif name == 'startup-notification':
        # The bundled GNU config.sub predates the musl triplet.
        shutil.copyfile(pkg.sdk.tmp / 'config.sub', pkg.src / 'config.sub')
        pkg.autotools(lf_cv_sane_realloc='yes')
    elif name == 'libunwind':
        cxx.libunwind(pkg)
    elif name == 'gcc':
        cxx.libstdcxx(pkg)
    elif name == 'elementary-xfce':
        # Use the upstream rasterizer for fixed sizes and keep symbolic SVGs.
        pkg.run(['make', '-C', 'svgtopng'], env=pkg.sdk.native)
        pkg.run(['sh', 'svgtopng/pngtheme.sh', name], env=pkg.sdk.native)
        theme = pkg.src / name
        pkg.replace(f'{name}/index.theme', 'Inherits=hicolor', '')
        (theme / 'index-hidpi.theme').unlink()
        shutil.copytree(theme, pkg.sdk.usr / 'share/icons' / name, symlinks=True)
        docs = pkg.sdk.usr / 'share/doc/xfce' / name
        shutil.copytree(pkg.src / 'licenses', docs / 'licenses')
        for notice in ('AUTHORS', 'CONTRIBUTORS'):
            shutil.copyfile(pkg.src / notice, docs / notice)
    elif name == 'fontforge':
        # Build a headless font generator on the host. Only its output ships.
        disabled = ('GUI PYTHON_SCRIPTING PYTHON_EXTENSION LIBSPIRO LIBGIF LIBJPEG '
                    'LIBPNG LIBREADLINE LIBTIFF WOFF2 HARFBUZZ DOCS')
        pkg.run(['cmake', '-S', '.', '-B', 'obj', '-G', 'Ninja', '-DCMAKE_BUILD_TYPE=Release',
                 '-DCMAKE_C_STANDARD=17', '-DBUILD_SHARED_LIBS=OFF',
                 *(f'-DENABLE_{feature}=OFF' for feature in disabled.split())], env=pkg.sdk.native)
        pkg.run(['ninja', '-C', 'obj', '-j' + jobs, 'bin/fontforge'], env=pkg.sdk.native)
        shutil.copy(pkg.src / 'obj/bin/fontforge', pkg.sdk.tools / 'fontforge')
    elif name == 'Font-TTF':
        shutil.copytree(pkg.src / 'lib', pkg.sdk.tmp / 'perl')
    elif name == 'IO-String':
        directory = pkg.sdk.tmp / 'perl/IO'
        directory.mkdir()
        shutil.copyfile(pkg.src / 'String.pm', directory / 'String.pm')
    elif name == 'dejavu-fonts':
        fonts = ['DejaVu' + face + '.ttf' for face in
                 ('Sans', 'Sans-Bold', 'SansMono', 'SansMono-Bold', 'Serif')]
        # Keep FontForge preferences and the Perl postprocessor private.
        env = dict(pkg.sdk.native, HOME=str(pkg.src), XDG_CONFIG_HOME=str(pkg.src / '.config'),
                   PERL5LIB=str(pkg.sdk.tmp / 'perl'), SOURCE_DATE_EPOCH='1469836800')
        pkg.run(['make', '-j' + jobs, *('build/' + f for f in fonts)], env=env)
        directory = pkg.sdk.usr / 'share/fonts/dejavu'
        directory.mkdir(parents=True)
        for font in fonts:
            shutil.copyfile(pkg.src / 'build' / font, directory / font)
    elif name == 'fast_float':
        shutil.copytree(pkg.src / 'include/fast_float', pkg.sdk.usr / 'include/fast_float')
    elif name == 'hwdata':
        shutil.copyfile(pkg.src / 'pnp.ids', pkg.sdk.tmp / 'pnp.ids')
    elif name == 'librsvg':
        # Use the C release and libxml2's const-correct SAX callback.
        pkg.replace('rsvg-css.c', 'rsvg_xml_noerror (void *data, xmlErrorPtr error)',
                    'rsvg_xml_noerror (void *data, const xmlError *error)')
        pkg.autotools('--enable-pixbuf-loader --disable-introspection --disable-vala --disable-gtk-doc',
                      make_args=['gdk_pixbuf_moduledir=/usr/lib/gdk-pixbuf-2.0/2.10.0/loaders'])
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
