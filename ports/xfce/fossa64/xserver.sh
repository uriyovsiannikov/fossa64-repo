#!/bin/bash
# Cross-build the upstream X.Org DIX, extensions and software framebuffer DDX.
set -euo pipefail
port=$PWD/ports/xfce/fossa64
cd build/xfce
d=$PWD
x=xorg-server-21.1.19
rm -rf -- "$x"
cp -a "$port/../upstream/xorg-server" "$x"
patch --batch -d "$x" -p1 < "$port/xserver.patch"
cp "$port/fossa.c" "$x/hw/vfb/"
# Match the XKB table installed with this desktop.
sed -nE 's/^[[:space:]]*<([A-Z0-9]+)>[[:space:]]*=[[:space:]]*([0-9]+);.*/#define XKB_CODE_\1 \2/p' \
    sysroot/usr/share/X11/xkb/keycodes/evdev >"$x/hw/vfb/fossa-keycodes.h"
cat >cross.ini <<CROSS
[binaries]
c = '$FOSSA64_SRC/src/build/musl/sysroot/bin/musl-gcc'
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'
[host_machine]
system = 'fossa64'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
[properties]
needs_exe_wrapper = true
sys_root = '$d/sysroot'
pkg_config_libdir = ['$d/sysroot/usr/lib/pkgconfig', '$d/sysroot/usr/share/pkgconfig']
[built-in options]
c_args = ['-I$d/sysroot/usr/include', '-I$FOSSA64_SRC/src/include', '-U__linux__', '-Ulinux', '-U__linux']
c_link_args = ['$XFCE_LOADER_FLAG', '-L$d/sysroot/usr/lib', '-Wl,--sysroot=$d/sysroot,--allow-shlib-undefined,-rpath-link,$d/sysroot/usr/lib']
CROSS
obj=build-$x
setup=()
if [[ -f "$obj"/meson-private/coredata.dat ]]; then setup+=(--wipe); fi
meson setup "${setup[@]}" --cross-file cross.ini --prefix=/usr --buildtype=release \
    --wrap-mode=nodownload -Dxorg=false -Dxnest=false -Dxvfb=true -Dglx=false \
    -Dglamor=false -Ddrm=false -Ddri1=false -Ddri2=false -Ddri3=false \
    -Dmitshm=false -Dudev=false -Dudev_kms=false -Dhal=false -Dsha1=libmd \
    -Dsecure-rpc=false -Dxdmcp=false -Ddocs=false -Ddevel-docs=false \
    -Ddefault_font_path=built-ins -Dxkb_dir=/usr/share/X11/xkb \
    -Dxkb_default_layout=us,ru -Dxkb_default_options=grp:alt_shift_toggle \
    -Dxkb_output_dir=/tmp -Dxkb_bin_dir=/usr/bin "$obj" "$x"
ninja -C "$obj" -j"${JOBS:-8}" hw/vfb/Xvfb
strip -o Xfossa "$obj"/hw/vfb/Xvfb
