"""Cross-build the X11 desktop in dependency order, isolated from the host."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

port = Path(__file__).resolve().parent
build = port.parents[1] / 'build/xfce'
musl = Path(os.environ['FOSSA64_SRC']) / 'src/build/musl/sysroot'
x11 = '--enable-x11 --disable-wayland'
libraries = '--disable-introspection --disable-vala --disable-gtk-doc'
components = {
    'libxfce4util': libraries,
    'xfconf': libraries,
    'libxfce4ui': f'{libraries} {x11} --enable-libsm --disable-epoxy --disable-tests',
    'libxfce4windowing': f'{x11} --disable-introspection --disable-gtk-doc --disable-tests',
    'exo': '--disable-gtk-doc',
    'garcon': '--disable-introspection --disable-gtk-doc',
    'tumbler': '--disable-gtk-doc --disable-cover-thumbnailer',
    'thunar': '--disable-introspection --disable-gtk-doc',
    'xfce4-settings': x11,
    'xfce4-appfinder': '',
    'xfce4-panel': f'{libraries} {x11}',
    'xfce4-session': f'{x11} --disable-polkit',
    'xfdesktop': f'{x11} --disable-tests --enable-file-icons',
    'xfwm4': '--disable-epoxy',
}


def environment(tmp, root):
    lib = root / 'usr/lib'
    # We link only shared libraries. pkgconf also expands Requires.private
    # for cflags, which would pull unrelated Wayland and static SDKs in.
    pc = tmp / 'pc'
    pc.mkdir()
    for file in (lib / 'pkgconfig').glob('*.pc'):
        (pc / file.name).write_text(''.join(line for line in file.read_text().splitlines(True)
                                           if not line.startswith('Requires.private:')))
    (lib / 'libintl.so').symlink_to('libintl.so.8')
    # The binary GDK supports several backends. Exo checks these macros
    # directly, so expose only the backend selected for the desktop.
    gdk = root / 'usr/include/gtk-3.0/gdk/gdkconfig.h'
    gdk.write_text(''.join(line for line in gdk.read_text().splitlines(True)
                          if not line.startswith(('#define GDK_WINDOWING_WAYLAND',
                                                  '#define GDK_WINDOWING_BROADWAY'))))
    env = dict(os.environ, LC_ALL='C', CC=str(musl / 'bin/musl-gcc'),
               CPPFLAGS=f'-I{root}/usr/include -U__linux__ -Ulinux -U__linux',
               CFLAGS='-O2', LDFLAGS=f'-L{musl}/lib -L{lib} -Wl,--sysroot={root},--allow-shlib-undefined',
               PKG_CONFIG_PATH='', PKG_CONFIG_SYSROOT_DIR=str(root),
               PKG_CONFIG_LIBDIR=f'{pc}:{lib}/pkgconfig:{root}/usr/share/pkgconfig',
               ICEAUTH='/usr/bin/iceauth')
    for tool in ('gdbus-codegen', 'glib-compile-resources', 'glib-genmarshal', 'glib-mkenums'):
        binary = shutil.which(tool)
        if not binary:
            raise RuntimeError(f'missing host tool {tool}')
        env[tool.upper().replace('-', '_')] = binary
    # Sub-builds have their own job limits and do not inherit jobserver FDs.
    env.pop('MAKEFLAGS', None)
    env.pop('MFLAGS', None)
    return env


def compile_core(tmp):
    root = tmp / 'root'
    shutil.copytree(build / 'sysroot', root, symlinks=True)
    env = environment(tmp, root)
    archives = {}
    for line in (port / 'sources').read_text().splitlines():
        if '/src/xfce/' in line:
            filename = line.rsplit('/', 1)[1]
            archives[filename.rsplit('-', 1)[0]] = filename
    for archive in archives.values():
        subprocess.run(['tar', 'xf', build / archive], cwd=tmp, check=True)
    visibility = tmp / archives['libxfce4windowing'].removesuffix('.tar.bz2') / 'xdt-gen-visibility'
    env['XDT_GEN_VISIBILITY'] = str(visibility)
    jobs = os.environ.get('JOBS', '8')
    host = subprocess.check_output(['gcc', '-dumpmachine'], text=True).strip()
    logs = build / 'logs'
    logs.mkdir(exist_ok=True)
    for name, options in components.items():
        src = tmp / archives[name].removesuffix('.tar.bz2')
        if name == 'tumbler':
            subprocess.run(['patch', '--batch', '-p1', '-i', port / 'tumbler.patch'],
                           cwd=src, check=True)
        obj = tmp / name
        obj.mkdir()
        print('XFCE: building', src.name, flush=True)
        # Use libtool's ELF/musl shared-library conventions. The compiler,
        # crt objects, interpreter and syscall interface are all Fossa64.
        configure = [src / 'configure', '--prefix=/usr', '--sysconfdir=/usr/etc', '--libdir=/usr/lib',
                     '--libexecdir=/usr/lib', f'--build={host}', '--host=x86_64-unknown-linux-musl',
                     f'--with-sysroot={root}', '--disable-static', *options.split()]
        logfile = logs / f'{name}.log'
        with logfile.open('w') as log:
            for command in (configure, ['make', '-j' + jobs], ['make', f'DESTDIR={root}', 'install-strip']):
                status = subprocess.run(command, cwd=obj, env=env, stdout=log, stderr=subprocess.STDOUT)
                if status.returncode:
                    print(logfile.read_text(errors='replace')[-2400:])
                    raise RuntimeError(f'failed to build {name}, see {logfile}')
        # A libtool archive from a DESTDIR install refers to the build
        # directory and can inject host paths into a subsequent link.
        for archive in (root / 'usr/lib').rglob('*.la'):
            archive.unlink()
        docs = root / 'usr/share/doc/xfce' / name
        docs.mkdir(parents=True, exist_ok=True)
        for notice in src.glob('COPYING*'):
            shutil.copyfile(notice, docs / notice.name)

    target = build / 'core'
    if target.exists():
        target.rename(tmp / 'old')
    root.rename(target)


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(dir=build) as temp:
        compile_core(Path(temp))
