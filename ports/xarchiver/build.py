import re
from sdk import cc, jobs


def build(app):
    (app.src / 'config.h').write_text(f'''#define PACKAGE "xarchiver"
#define PACKAGE_NAME "Xarchiver"
#define PACKAGE_BUGREPORT "https://github.com/ib/xarchiver/issues"
#define PACKAGE_VERSION "{app.version}"
#define VERSION PACKAGE_VERSION
#define GETTEXT_PACKAGE PACKAGE
#define LOCALEDIR "/usr/share/locale"
#define PIXMAPSDIR "/usr/share/xarchiver/pixmaps"
#define HTMLDIR "/usr/share/doc/xarchiver"
#define HAVE_MMAP 1
#define HAVE_MKDTEMP 1
#define HAVE_STRCASESTR 1
''')
    sources = sorted(f for f in app.src.glob('src/**/*.c') if f.name != 'sexy-icon-entry.c')
    app.gtk(sources, '-D_GNU_SOURCE')
    for icon in app.src.glob('pixmaps/*.png'):
        app.put('share/xarchiver/pixmaps/' + icon.name, icon)
    entry = app.put('share/applications/xarchiver.desktop', app.src / 'xarchiver.desktop.in')
    entry.write_text(re.sub(r'^_', '', entry.read_text(), flags=re.M))

    # Xarchiver delegates archive operations to a command-line backend.
    # The DFSG source distribution omits the non-free RAR decoder.
    src = app.sdk.tmp / '7zip'
    obj = src / 'CPP/7zip/Bundles/Alone2'
    headers = app.sdk.usr / 'include/c++/14'
    compiler = f'{cc} -U__linux__ -Ulinux -U__linux -ffile-prefix-map={src}=.'
    app.run(['make', '-j' + jobs, '-f', 'makefile.gcc', 'O=obj', 'CFLAGS_WARN_WALL=',
             'DISABLE_RAR=1', f'CC={compiler}',
             f'CXX={compiler} -std=gnu++17 -nostdinc++ -I{headers} -I{headers}/x86_64-linux-musl',
             'LDFLAGS=' + app.env['LDFLAGS'],
             'LIB2=-lstdc++ -Wl,--no-as-needed,--eh-frame-hdr -lunwind'], obj, app.sdk.native)
    app.binary('bin/7zz', obj / 'obj/7zz')
    for file in ('License.txt', 'copying.txt'):
        app.put('share/doc/xarchiver/7zip/' + file, src / 'DOC' / file)
