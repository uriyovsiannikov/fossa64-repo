"""Assemble the desktop payload from the private Fossa64 builds."""
import os
from pathlib import Path
import re
import shlex
import shutil
import struct
import subprocess
import tempfile
from xml.etree import ElementTree as ET

port = Path(__file__).resolve().parent
build = port.parents[2] / 'build/xfce'
root = build / 'core'
base = '/libexec/ld-fossa64.so.1'
native = '/usr/lib/ld-fossa64.so.1'


class Stage:
    def __init__(self, tree):
        self.tree = tree
        self.installed = set()

    def copy(self, name, source=None):
        target = self.tree / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source or root / name, target)
        target.chmod(0o644)
        return target

    def data(self, directory):
        for source in sorted((root / directory).rglob('*')):
            if source.is_file():
                self.copy(source.relative_to(root))

    def elf(self, name, source=None):
        if name in self.installed:
            return
        self.installed.add(name)
        target = self.copy(name, source)
        with target.open('rb') as stream:
            header = stream.read(20)
        if header[:6] != b'\x7fELF\x02\x01' or struct.unpack_from('<H', header, 18)[0] != 62:
            raise ValueError(f'not an x86_64 ELF file: {name}')
        target.chmod(0o755)
        dynamic = subprocess.check_output(['readelf', '-ldW', target], text=True,
                                          env=dict(os.environ, LC_ALL='C'))
        interp = re.search(r'\[Requesting program interpreter: ([^]]+)\]', dynamic)
        expected = base if name == 'usr/bin/startxfce4' else native
        if interp is not None and interp[1] != expected:
            raise ValueError(f'unexpected interpreter in {name}: {interp[1]}')
        if interp is None and name.startswith(('usr/bin/', 'usr/libexec/')):
            raise ValueError(f'missing interpreter in {name}')
        if re.search(r'\((?:RPATH|RUNPATH)\).*?\[[^\]]+\]', dynamic):
            raise ValueError(f'unexpected runtime search path in {name}')
        for dep in re.findall(r'\(NEEDED\).*?\[(.*?)\]', dynamic):
            if dep == 'libc.so.1':
                continue  # provided by the native musl interpreter
            if '/' in dep or dep in ('', '.', '..'):
                raise ValueError(f'invalid library name in {name}: {dep}')
            file = root / 'usr/lib' / dep
            if not file.is_file() or not file.resolve().is_relative_to(root):
                raise FileNotFoundError(f'{name} needs {dep}')
            self.elf('usr/lib/' + dep, file)

    def programs(self):
        for name in ('Xfossa', 'startxfce4', 'iceauth', 'xfce4-terminal'):
            self.elf('usr/bin/' + name, build / name)
        for name in (
            'dbus-daemon dbus-send gdk-pixbuf-query-loaders xauth xdpyinfo xprop xwininfo xkbcomp setxkbmap xrandr '
            'xfce4-session xfce4-session-logout xfce4-panel xfwm4 xfdesktop xfsettingsd '
            'xfconf-query thunar xfce4-appfinder exo-open exo-desktop-item-edit xfce4-about '
            'xfce4-settings-manager xfce4-settings-editor xfce4-mime-helper xfce4-mime-settings '
            'xfce4-session-settings xfce4-appearance-settings xfce4-accessibility-settings '
            'xfce4-display-settings xfce4-keyboard-settings xfce4-mouse-settings xfce4-find-cursor '
            'xfdesktop-settings xfwm4-settings xfwm4-tweaks-settings xfwm4-workspace-settings'
        ).split():
            self.elf('usr/bin/' + name)
        self.elf('usr/libexec/iceauth', root / 'usr/bin/iceauth')
        self.elf('usr/lib/gio/modules/libgiofossa.so', build / 'libgiofossa.so')
        self.elf('usr/lib/tumbler-1/tumblerd')
        for plugin in sorted(root.glob('usr/lib/tumbler-1/plugins/**/*.so')):
            self.elf(str(plugin.relative_to(root)))
        self.elf('usr/lib/xfce4/xfconf/xfconfd')
        self.elf('usr/lib/xfce4/xfwm4/helper-dialog')
        self.elf('usr/lib/xfce4/panel/wrapper-2.0')
        for plugin in sorted(root.glob('usr/lib/xfce4/panel/plugins/lib*.so')):
            if plugin.name != 'libthunar-tpa.so':
                self.elf(str(plugin.relative_to(root)))
        for loader in sorted(root.glob('usr/lib/gdk-pixbuf-2.0/*/loaders/*.so')):
            self.elf(str(loader.relative_to(root)))

    def configure(self):
        self.copy('usr/lib/ld-fossa64.so.1', build / 'ld-fossa64.so.1').chmod(0o755)
        self.copy('usr/etc/dbus-1/xfce.conf', port / 'session.conf')
        for entry in sorted(root.glob('usr/share/dbus-1/services/org.xfce.*.service')):
            path = self.copy(entry.relative_to(root))
            path.write_text(path.read_text().replace('/usr/bin/Thunar', '/usr/bin/thunar'))
        self.copy('usr/etc/xdg/tumbler/tumbler.rc')
        self.data('usr/share/X11/xkb')
        self.data('usr/share/X11/locale')
        self.copy('usr/share/X11/XErrorDB')
        self.copy('usr/etc/fonts/fonts.conf', port / 'fonts.conf')
        self.copy('usr/etc/xdg/xfce4/panel/default.xml', port / 'panel.xml')
        # The session starts xfsettingsd itself. Keep its SM metadata
        # available without running a second daemon during autostart.
        settings_entry = self.copy('usr/etc/xdg/autostart/xfsettingsd.desktop')
        settings_entry.write_text(settings_entry.read_text() + '\nHidden=true\n')
        self.copy('usr/etc/xdg/xfce4/helpers.rc').write_text(
            'FileManager=thunar\nTerminalEmulator=xfce4-terminal\n')
        channels = Path('usr/etc/xdg/xfce4/xfconf/xfce-perchannel-xml')
        self.copy(channels / 'xfce4-panel.xml', port / 'panel.xml')
        session = ET.parse(root / channels / 'xfce4-session.xml')
        for value in session.iterfind(".//value[@value='Thunar']"):
            value.set('value', 'thunar')
        startup = ET.SubElement(session.getroot(), 'property', name='startup', type='empty')
        for agent in ('ssh-agent', 'gpg-agent'):
            group = ET.SubElement(startup, 'property', name=agent, type='empty')
            ET.SubElement(group, 'property', name='enabled', type='bool', value='false')
        session.write(self.tree / channels / 'xfce4-session.xml')
        settings = ET.parse(root / channels / 'xsettings.xml')
        settings.find(".//property[@name='IconThemeName']").set('value', 'elementary-xfce')
        settings.find(".//property[@name='CursorThemeName']").set('value', 'DMZ-White')
        settings.find(".//property[@name='CursorThemeSize']").set('value', '24')
        settings.write(self.tree / channels / 'xsettings.xml')
        shortcuts = ET.parse(root / channels / 'xfce4-keyboard-shortcuts.xml')
        commands = shortcuts.find("./property[@name='commands']/property[@name='default']")
        for key in list(commands):
            command = key.get('value')
            if command == 'xfce4-popup-applicationsmenu':
                key.set('value', 'xfce4-panel --plugin-event=applicationsmenu:popup:bool:false')
            elif command == 'exo-open --launch TerminalEmulator':
                key.set('value', 'xfce4-terminal')
            elif not (self.tree / 'usr/bin' / command.split()[0]).is_file() or 'exo-open' in command:
                commands.remove(key)
        shortcuts.write(self.tree / channels / 'xfce4-keyboard-shortcuts.xml')
        defaults = self.copy('usr/share/xfwm4/defaults')
        defaults.write_text(defaults.read_text().replace('use_compositing=true', 'use_compositing=false'))

    def terminal_resources(self):
        # The release uses intltool annotations in desktop and theme files.
        term = build / 'xfce4-terminal-1.1.3'
        for pattern, directory in [('*.desktop.in', 'usr/share/applications'),
                                   ('colorschemes/*.theme.in', 'usr/share/xfce4/terminal/colorschemes')]:
            for template in sorted(term.glob(pattern)):
                target = self.copy(f'{directory}/{template.stem}', template)
                target.write_text(re.sub(r'^_', '', template.read_text(), flags=re.MULTILINE))

    def cursors(self, tmp):
        deps = port.parent / 'deps'
        source = deps / 'dmz-cursor-theme'
        # Build the host tool in the staging scratch directory. The original
        # DMZ scripts preserve frame delays, hotspots and legacy shape names.
        (tmp / 'config.h').write_text('#define PACKAGE_VERSION "1.0.9"\n')
        flags = subprocess.check_output(
            ['pkg-config', '--cflags', '--libs', 'xcursor', 'libpng', 'x11'], text=True)
        subprocess.run([*shlex.split(os.environ.get('HOST_CC', 'cc')), '-O2', '-I', tmp,
                        deps / 'xcursorgen/xcursorgen.c', '-o', tmp / 'xcursorgen',
                        *shlex.split(flags)], check=True)
        env = dict(os.environ, PATH=f"{tmp}:{os.environ['PATH']}")
        icons = Path('usr/share/icons')
        for name in ('DMZ-White', 'DMZ-Black'):
            work = tmp / name
            shutil.copytree(source / name / 'pngs', work / 'pngs')
            subprocess.run(['sh', '-e', 'make.sh'], cwd=work / 'pngs', env=env, check=True)
            self.copy(icons / name / 'index.theme', source / name / 'index.theme')
            # Package ordinary files so alias names also work on SilliconFS.
            for cursor in sorted((work / 'xcursors').iterdir()):
                self.copy(icons / name / 'cursors' / cursor.name, cursor)
        # Xlib clients starting before xfsettingsd use the default theme.
        self.copy(icons / 'default/index.theme', source / 'default.theme')
        self.copy('usr/share/doc/xfce/dmz-cursor-theme/COPYING', source / 'COPYING')

    def resources(self, tmp):
        self.cursors(tmp)
        self.terminal_resources()
        self.copy('usr/share/backgrounds/xfce/fossa64.png')
        for directory in ('usr/etc/xdg/menus', 'usr/share/desktop-directories',
                          'usr/share/themes/Default/xfwm4', 'usr/share/doc/xfce',
                          'usr/share/icons/elementary-xfce'):
            self.data(directory)
        # Xfwm also requests application icons by their legacy WM_CLASS.
        icons = self.tree / 'usr/share/icons/elementary-xfce'
        for legacy, app in {
            'xfce4-panel': 'panel', 'xfdesktop': 'xfdesktop', 'xfwm4': 'xfwm4',
            'xfce4-terminal': 'terminal', 'xfce4-session': 'session',
            'xfce4-appfinder': 'appfinder', 'thunar': 'thunar', 'Thunar': 'thunar',
        }.items():
            for icon in icons.glob(f'apps/*/org.xfce.{app}.png'):
                alias = icon.with_name(legacy + '.png')
                if not alias.exists():
                    self.copy(alias.relative_to(self.tree), icon)
        for helper in ('thunar', 'xfce4-terminal'):
            self.copy(f'usr/share/xfce4/helpers/{helper}.desktop')
        for plugin in sorted(root.glob('usr/share/xfce4/panel/plugins/*.desktop')):
            if plugin.name != 'thunar-tpa.desktop':
                self.copy(plugin.relative_to(root))
        for entry in sorted(root.glob('usr/share/applications/*.desktop')):
            if entry.stem in ('xfce4-web-browser', 'xfce4-mail-reader', 'org.gnome.Vte.App.Gtk3'):
                continue
            path = self.copy(entry.relative_to(root))
            if entry.stem == 'thunar-settings':
                # The upstream shortcut uses a shell script with command substitution.
                command = ('dbus-send --session --print-reply --dest=org.xfce.FileManager '
                           '/org/xfce/FileManager org.xfce.FileManager.DisplayPreferencesDialog string: string:')
                path.write_text(path.read_text().replace('Exec=thunar-settings', 'Exec=' + command))
        # There is no fallback theme for a missing launcher icon.
        available = {path.stem for path in icons.rglob('*') if path.suffix in ('.png', '.svg')}
        for entry in (self.tree / 'usr/share/applications').glob('*.desktop'):
            for name in re.findall(r'^Icon=(.+)$', entry.read_text(), re.MULTILINE):
                if name not in available:
                    raise ValueError(f'{entry.name}: missing elementary-xfce icon {name}')
        for font in ('Sans', 'Sans-Bold', 'SansMono', 'SansMono-Bold', 'Serif'):
            self.copy(f'usr/share/fonts/dejavu/DejaVu{font}.ttf')

        schemas = Path('usr/share/glib-2.0/schemas')
        (self.tree / schemas).mkdir(parents=True)
        subprocess.run(['glib-compile-schemas', '--targetdir', self.tree / schemas,
                        root / schemas], check=True)
        mime = tmp / 'mime'
        shutil.copytree(root / 'usr/share/mime/packages', mime / 'packages')
        subprocess.run(['update-mime-database', mime], check=True,
                       env=dict(os.environ, XDG_DATA_HOME=str(tmp)))
        for file in sorted(mime.iterdir()):
            if file.is_file():
                self.copy('usr/share/mime/' + file.name, file)
        for manifest in ('sources', 'dependencies'):
            self.copy('usr/share/doc/xfce/' + manifest, port / manifest)
        self.copy('usr/share/doc/xfce/X.Org-COPYING', build / 'xorg-server-21.1.19/COPYING')
        self.copy('usr/share/doc/xfce/Terminal-COPYING', build / 'xfce4-terminal-1.1.3/COPYING')


def main():
    with tempfile.TemporaryDirectory(dir=build) as temp:
        tmp = Path(temp)
        stage = Stage(tmp / 'stage/xfce')
        stage.programs()
        stage.configure()
        stage.resources(tmp)
        target = build / 'stage'
        if target.exists():
            target.rename(tmp / 'old')
        (tmp / 'stage').rename(target)
        print(f'XFCE: installed {len(stage.installed)} native executables and shared objects')


if __name__ == '__main__':
    main()
