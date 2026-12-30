from sdk import cc


def build(app):
    # Link the EXIF reader privately. No global headers or library symlinks
    # are installed on the guest.
    src = app.sdk.tmp / 'libexif'
    (src / 'config.h').write_text('#define HAVE_LOCALTIME_R 1\n#define GETTEXT_PACKAGE "libexif"\n')
    files = sorted(f for f in (src / 'libexif').rglob('*.c') if f.parent.name != 'apple')
    app.run([cc, '-O2', '-std=gnu17', '-fPIC', '-I.', '-Ilibexif', '-DHAVE_CONFIG_H',
             *app.sdk.includes, '-c', *files], src)
    app.run(['ar', 'rcs', app.sdk.lib / 'libexif.a', *sorted(src.glob('*.o'))], src)
    (app.sdk.usr / 'include/libexif').symlink_to(src / 'libexif')
    pc = (src / 'libexif.pc.in').read_text()
    for key, value in {'prefix': '/usr', 'exec_prefix': '/usr', 'libdir': '/usr/lib',
                       'includedir': '/usr/include', 'VERSION': '0.6.26'}.items():
        pc = pc.replace('@' + key + '@', value)
    (app.sdk.lib / 'pkgconfig/libexif.pc').write_text(pc)
    app.meson('-Dlibx11=enabled')
    app.binary('bin/ristretto')
    desktop = 'share/applications/org.xfce.ristretto.desktop'
    app.put(desktop, app.sdk.usr / desktop)
    app.put('share/doc/ristretto/libexif-COPYING', src / 'COPYING')
