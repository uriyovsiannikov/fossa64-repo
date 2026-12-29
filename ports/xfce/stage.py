"""Assemble the desktop payload without host binaries, APK scripts or symlinks."""
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile
from xml.etree import ElementTree as ET

port = Path(__file__).resolve().parent
build = port.parents[1] / 'build/xfce'
root = build / 'core'
base = b'/libexec/ld-fossa64.so.1\0'
native = b'/usr/lib/ld-fossa64.so.1\0'
musl = b'/lib/ld-musl-x86_64.so.1\0'


def retarget(path):
    # The three paths have equal size. Change only the PT_INTERP segment,
    # leaving offsets, loadable segments and ordinary strings intact.
    with path.open('r+b') as f:
        header = f.read(64)
        if header[:6] != b'\x7fELF\x02\x01' or struct.unpack_from('<H', header, 18)[0] != 62:
            raise ValueError(f'not an x86_64 ELF file: {path}')
        offset, = struct.unpack_from('<Q', header, 32)
        size, count = struct.unpack_from('<HH', header, 54)
        for i in range(count):
            f.seek(offset + i * size)
            kind, start, length = struct.unpack('<I4xQ16xQ', f.read(40))
            if kind == 3:
                f.seek(start)
                if length != len(native) or f.read(length) not in (base, native, musl):
                    raise ValueError(f'unexpected interpreter in {path}')
                f.seek(start)
                f.write(native)
                return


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
        # The launcher uses the base loader so it can diagnose a missing
        # runtime. All desktop clients use the packaged musl interpreter.
        if name != 'usr/bin/startxfce4':
            retarget(target)
        target.chmod(0o755)
        dynamic = subprocess.check_output(['readelf', '-dW', target], text=True,
                                          env=dict(os.environ, LC_ALL='C'))
        if re.search(r'\((?:RPATH|RUNPATH)\).*?\[[^\]]+\]', dynamic):
            raise ValueError(f'unexpected runtime search path in {name}')
        for dep in re.findall(r'\(NEEDED\).*?\[(.*?)\]', dynamic):
            if dep in ('libc.musl-x86_64.so.1', 'libc.so.1'):
                continue  # provided by the native musl interpreter
            if '/' in dep or dep in ('', '.', '..'):
                raise ValueError(f'invalid library name in {name}: {dep}')
            for libdir in ('usr/lib', 'lib'):
                file = root / libdir / dep
                if file.is_file():
                    self.elf('usr/lib/' + dep, file)
                    break
            else:
                raise FileNotFoundError(f'{name} needs {dep}')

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
        settings.find(".//property[@name='IconThemeName']").set('value', 'adwaita-xfce')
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
        for size in ('16x16', '32x32', '48x48', 'scalable'):
            for icon in sorted((term / 'icons' / size).glob('org.xfce.terminal*')):
                self.copy(f'usr/share/icons/hicolor/{size}/apps/{icon.name}', icon)

    def resources(self, tmp):
        self.terminal_resources()
        for directory in ('usr/etc/xdg/menus', 'usr/share/desktop-directories',
                          'usr/share/themes/Default/xfwm4', 'usr/share/doc/xfce',
                          'usr/share/backgrounds/xfce', 'usr/share/icons/adwaita-xfce'):
            self.data(directory)
        for helper in ('thunar', 'xfce4-terminal'):
            self.copy(f'usr/share/xfce4/helpers/{helper}.desktop')
        for plugin in sorted(root.glob('usr/share/xfce4/panel/plugins/*.desktop')):
            if plugin.name != 'thunar-tpa.desktop':
                self.copy(plugin.relative_to(root))
        for entry in sorted(root.glob('usr/share/applications/*.desktop')):
            if entry.stem in ('xfce4-web-browser', 'xfce4-mail-reader'):
                continue
            path = self.copy(entry.relative_to(root))
            if entry.stem == 'thunar-settings':
                # The upstream shortcut uses a shell script with command substitution.
                command = ('dbus-send --session --print-reply --dest=org.xfce.FileManager '
                           '/org/xfce/FileManager org.xfce.FileManager.DisplayPreferencesDialog string: string:')
                path.write_text(path.read_text().replace('Exec=thunar-settings', 'Exec=' + command))
        for theme, sizes in [('Adwaita', '16x16 scalable symbolic'),
                             ('hicolor', '16x16 32x32 48x48 scalable')]:
            self.copy(f'usr/share/icons/{theme}/index.theme')
            for size in sizes.split():
                self.data(f'usr/share/icons/{theme}/{size}')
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
        self.copy('usr/share/doc/xfce/sources', port / 'sources')
        self.copy('usr/share/doc/xfce/X.Org-COPYING', build / 'xorg-server-21.1.19/COPYING')
        self.copy('usr/share/doc/xfce/Terminal-COPYING', build / 'xfce4-terminal-1.1.3/COPYING')


def main():
    with tempfile.TemporaryDirectory(dir=build) as temp:
        tmp = Path(temp)
        stage = Stage(tmp / 'stage/xfce')
        stage.programs()
        stage.configure()
        stage.resources(tmp)
        # Keep both archives within the native 64 MiB / 1024 file limits.
        # Move the shared runtime and its largest icon theme as a unit.
        runtime = tmp / 'stage/xfce-runtime'
        for directory in ('usr/lib', 'usr/share/icons/Adwaita', 'usr/share/fonts',
                          'usr/share/mime', 'usr/share/glib-2.0'):
            dest = runtime / directory
            dest.parent.mkdir(parents=True, exist_ok=True)
            (stage.tree / directory).rename(dest)
        # Keep the application-specific binaries with their launchers.
        (stage.tree / 'usr/lib').mkdir()
        for directory in ('usr/lib/xfce4', 'usr/lib/tumbler-1'):
            (runtime / directory).rename(stage.tree / directory)
        target = build / 'stage'
        if target.exists():
            target.rename(tmp / 'old')
        (tmp / 'stage').rename(target)
        print(f'XFCE: installed {len(stage.installed)} native executables and shared objects')


if __name__ == '__main__':
    main()
