"""Drive the shipping Xfce ISO over QMP and inspect its actual framebuffer."""
import argparse
import json
import os
from pathlib import Path
import re
import select
import subprocess
import sys
import time

parser = argparse.ArgumentParser()
parser.add_argument('iso')
parser.add_argument('accel', choices=('kvm', 'tcg'))
parser.add_argument('cpu')
parser.add_argument('--install-test', action='store_true')
args = parser.parse_args()
iso, accel, cpu, install_test = args.iso, args.accel, args.cpu, args.install_test
out = Path(iso).parent / (('check-install-' if install_test else 'check-') + accel)
out.mkdir(exist_ok=True)
log = out / 'serial.log'
log.write_bytes(b'')
shot = out / 'frame.ppm'
qemu = subprocess.Popen([
    os.environ['QEMU'], '-accel', accel, '-cpu', cpu, '-m', '2048', '-smp', '2',
    '-nic', 'none', '-display', 'none', '-no-reboot',
    '-drive', 'if=pflash,format=raw,readonly=on,file=' + os.environ['OVMF_CODE'],
    '-cdrom', iso, '-serial', 'file:' + str(log), '-qmp', 'stdio',
], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)


def receive():
    if not select.select([qemu.stdout], [], [], 30)[0]:
        raise RuntimeError('No QMP response')
    return json.loads(qemu.stdout.readline())


def qmp(command, **arguments):
    data = json.dumps({'execute': command, 'arguments': arguments})
    qemu.stdin.write((data + '\n').encode())
    while True:
        response = receive()
        if 'error' in response:
            raise RuntimeError(response['error'])
        if 'return' in response:
            return response['return']


def monitor(command):
    error = qmp('human-monitor-command', **{'command-line': command})
    if error:
        raise RuntimeError(error)


def click(dx, dy):
    monitor(f'mouse_move {dx} {dy}')
    time.sleep(0.35)
    monitor('mouse_button 1')
    time.sleep(0.15)
    monitor('mouse_button 0')


def press(key):
    # Send both halves of a chord together so a slow TCG guest cannot
    # repeat a key while QEMU is waiting to schedule a release timer.
    keys = key.split('-')
    events = [{'type': 'key', 'data': {'down': down,
               'key': {'type': 'qcode', 'data': code}}}
              for down, codes in ((True, keys), (False, reversed(keys))) for code in codes]
    qmp('input-send-event', events=events)
    time.sleep(0.13 if accel == 'kvm' else 0.26)


def type_text(text):
    for char in text:
        key = {'/': 'slash', ' ': 'spc', '-': 'minus', '.': 'dot', '\n': 'ret'}.get(char, char)
        press('shift-' + char.lower() if char.isupper() else key)


def enter(command):
    type_text(command + '\n')


def wait_for(predicate, description):
    deadline = time.monotonic() + (90 if accel == 'kvm' else 420)
    while time.monotonic() < deadline and qemu.poll() is None:
        if predicate():
            print('  OK', description, flush=True)
            return
        time.sleep(0.3)
    raise RuntimeError('Timeout or QEMU exit while checking ' + description)


class Frame:
    def __init__(self):
        qmp('screendump', filename=str(shot))
        header, size, maximum, self.pixels = shot.read_bytes().split(b'\n', 3)
        if (header, size, maximum) != (b'P6', b'1024 768', b'255'):
            raise RuntimeError('Unexpected screen format ' + repr(size))

    def count(self, x, y, width, height, color):
        rgb = bytes.fromhex(color)
        return sum(self.pixels.count(rgb, i, i + 3 * width)
                   for i in range(3 * (y * 1024 + x), 3 * ((y + height) * 1024 + x), 3 * 1024))

    def patch_count(self, x, y, color):
        # Sample a 40x40 patch. Scaling and texture change individual pixels.
        count = 0
        for row in range(y, y + 40, 2):
            for col in range(x, x + 40, 2):
                start = 3 * (row * 1024 + col)
                rgb = self.pixels[start:start + 3]
                if all(abs(a - b) < 30 for a, b in zip(rgb, color)):
                    count += 1
        return count

    def textured(self, y):
        # A letterbox band is flat even when it matches the sky color.
        start = 3 * (1024 * y + 370)
        return len(set(self.pixels[start:start + 768:3])) >= 8

    def desktop(self):
        # Panel, Home folder, pink moon and the Fossa64 mascot at bottom right.
        return (self.count(0, 0, 900, 32, '353535') > 11000 and
                self.patch_count(41, 58, (233, 212, 176)) > 180 and
                self.textured(48) and self.textured(754) and
                self.patch_count(800, 198, (243, 144, 167)) > 340 and
                self.patch_count(886, 620, (202, 111, 65)) > 165)

    def dmz_cursor(self, white):
        # The pointer starts at screen center. Check its vertical outline
        # and shaded interior so a stock X cursor cannot pass as either DMZ.
        for y in range(389, 394):
            start = 3 * (y * 1024 + 511)
            edge, fill = self.pixels[start], self.pixels[start + 9]
            if (fill - edge if white else edge - fill) < 200:
                return False
        return True

    def file_icon(self):
        return self.patch_count(42, 294, (231, 231, 231)) > 225


def frame(name, predicate):
    wait_for(lambda: predicate(Frame()), name)
    (out / (name + '.ppm')).write_bytes(shot.read_bytes())


def session(number):
    wait_for(lambda: all(log.read_bytes().count(s) >= number for s in (
        b'X.Org Fossa64 1024x768', b'starting Xfce on :0 as uid 1000',
        b"Successfully activated service 'org.xfce.Xfconf'")), 'X.Org and session D-Bus')
    frame('desktop' + str(number), lambda f: f.desktop() and f.file_icon() == (number == 2))
    service = b"Successfully activated service 'org.freedesktop.thumbnails.Thumbnailer1'"
    wait_for(lambda: log.read_bytes().count(service) >= number, 'Tumbler thumbnail service')


def prompt(offset):
    wait_for(lambda: b'/% ' in log.read_bytes()[offset:], 'console prompt')


def processes():
    offset = log.stat().st_size
    enter('ps')
    wait_for(lambda: b'running ps' in log.read_bytes()[offset:], 'guest process list')
    rows = re.findall(rb'^ *\d+ +\d+ +\d+ +\w+ +(\S+)', log.read_bytes()[offset:], re.M)
    if sorted(rows) != [b'init', b'ps', b'sh']:
        raise RuntimeError(f'Unexpected processes after logout: {rows}')


def stop_session():
    offset = log.stat().st_size
    press('f12')
    prompt(offset)
    processes()


def package_command(args, result):
    offset = log.stat().st_size
    enter('doas pkg ' + args)
    # Ignore the shell redrawing its prompt while we type.
    wait_for(lambda: b'/% ' in log.read_bytes()[offset:].partition(b'\n')[2], 'pkg ' + args)
    output = log.read_bytes()[offset:].partition(b'\n')[2]
    if result not in output:
        raise RuntimeError(f'Unexpected output from pkg {args}: {output!r}')


def check_packages():
    prompt(0)
    package_command('add /opt/xfce.spkg', b'Installed xfce ')
    package_command('list -i', b'Installed packages (1)')
    enter('startxfce4')
    session(1)
    stop_session()
    package_command('remove xfce', b'Removed xfce')
    package_command('list -i', b'Installed packages (0)')


def check_live():
    session(1)
    frame('dmz-white', lambda f: f.dmz_cursor(white=True))
    click(-390, -369)
    frame('terminal', lambda f: f.count(200, 230, 470, 170, '000000') > 70000)
    time.sleep(1)
    enter('xfconf-query -c xsettings -p /Gtk/CursorThemeName -s DMZ-Black')
    enter('touch Desktop/xfce-test')
    if accel == 'tcg':
        time.sleep(2)
    # Switch to Russian, then correct a typo in the middle of the name.
    type_text('touch Desktop/')
    press('alt-shift')
    type_text('ghbzn')  # прият
    press('left')
    press('backspace')
    type_text('dt')  # ве
    press('alt-shift')
    press('ret')
    enter('exit')
    frame('notification', lambda f: f.desktop() and f.file_icon())
    monitor('mouse_move 390 369')
    frame('dmz-black', lambda f: f.dmz_cursor(white=False))
    click(-352, -369)
    frame('thunar', lambda f: f.count(180, 160, 440, 340, 'ffffff') > 100000)
    # Wait for the launch before leaving the button. On TCG pointer
    # motion can otherwise be coalesced with the release into a drag.
    monitor('mouse_move 0 300')
    press('alt-f4')
    wait_for(lambda: Frame().desktop(), 'close Thunar')
    click(-125, -300)
    frame('menu', lambda f: f.count(5, 44, 158, 198, '2f2f2f') > 18000)
    click(0, 216)
    frame('logout', lambda f: f.count(344, 370, 337, 63, 'faf9f8') > 7000)
    click(370, 166)
    wait_for(lambda: b'Xfce stopped.' in log.read_bytes(), 'Xfce logout')
    prompt(log.read_bytes().index(b'Xfce stopped.'))
    enter('stat /home/user/Desktop/xfce-test')
    wait_for(lambda: b'Type: regular file' in log.read_bytes(), 'file created through the PTY')
    enter('ls /home/user/Desktop')
    wait_for(lambda: 'привет'.encode() in log.read_bytes(), 'XKB switching and UTF-8 editing')
    processes()
    enter('startxfce4')
    session(2)
    stop_session()


try:
    receive()
    qmp('qmp_capabilities')
    if install_test:
        check_packages()
    else:
        check_live()
    if any(s in log.read_bytes() for s in (b'CRITICAL', b'Fatal server error', b'panic:')):
        raise RuntimeError('Error reported on serial console')
    if install_test:
        print('XFCE_PKG_PASS: guest install, X.Org, Xfce and removal')
    else:
        print('XFCE_PASS: X.Org, D-Bus, Xfce, terminal, file events, Thunar, logout, restart and F12')
except Exception:
    print(log.read_text(errors='replace')[-2000:], file=sys.stderr)
    print(f'See {out} for the serial log and screenshots', file=sys.stderr)
    raise
finally:
    if qemu.poll() is None:
        qemu.terminate()
    qemu.wait(timeout=10)
