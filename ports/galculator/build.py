import re


def build(app):
    (app.src / 'config.h').write_text(f'''#define PACKAGE "galculator"
#define VERSION "{app.version}"
#define PACKAGE_LOCALE_DIR "/usr/share/locale"
#define PACKAGE_UI_DIR "/usr/share/galculator/ui"
''')
    app.run(['flex', '-o', 'src/flex_parser.c', 'src/flex_parser.l'], env=app.sdk.native)
    app.gtk(sorted(app.src.glob('src/*.c')), '-fcommon')
    for ui in app.src.glob('ui/*.ui*'):
        if 'gtk2' in ui.name or 'hildon' in ui.name or 'ume' in ui.name:
            continue
        target = app.put('share/galculator/ui/' + ui.name.removesuffix('.in'), ui)
        target.write_text(target.read_text().replace('@VERSION@', app.version))
    desktop = app.put('share/applications/galculator.desktop', app.src / 'galculator.desktop.in')
    desktop.write_text(re.sub(r'^_', '', desktop.read_text(), flags=re.M)
                       .replace('Icon=galculator', 'Icon=accessories-calculator'))
