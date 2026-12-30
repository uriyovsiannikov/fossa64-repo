import shutil


def build(app):
    mousepad = app.src
    app.src = app.sdk.tmp / 'gtksourceview'
    app.meson('-Dgir=false -Dvapi=false -Dgtk_doc=false')
    app.put('share/doc/mousepad/GtkSourceView-COPYING', app.src / 'COPYING')
    app.src = mousepad

    # Keep Mousepad's compiled schema separate from Xfce's schema cache.
    app.replace('mousepad/Makefile.in', '$(datadir)/glib-2.0/schemas',
                '$(datadir)/mousepad/schemas')
    app.autotools('--enable-gtksourceview4 --enable-keyfile-settings --disable-polkit '
                  '--disable-plugin-gspell --disable-plugin-test --disable-schemas-compile')
    app.binary('bin/mousepad')
    for pattern in ('libmousepad.so.[0-9]', 'libgtksourceview-4.so.[0-9]',
                    'mousepad/plugins/*.so'):
        for library in app.sdk.lib.glob(pattern):
            app.binary(str(library.relative_to(app.sdk.usr)))
    for entry in app.sdk.usr.glob('share/applications/org.xfce.mousepad*.desktop'):
        app.put(entry.relative_to(app.sdk.usr), entry)
    shutil.copytree(app.sdk.usr / 'share/gtksourceview-4', app.tree / 'usr/share/gtksourceview-4')
    schema = app.put('share/mousepad/schemas/org.xfce.mousepad.gschema.xml',
                     mousepad / 'mousepad/org.xfce.mousepad.gschema.xml')
    app.run(['glib-compile-schemas', '--strict', schema.parent], env=app.sdk.native)
