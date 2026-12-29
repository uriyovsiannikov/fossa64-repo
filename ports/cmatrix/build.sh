#!/bin/sh
set -eu
root=$FOSSA64_REPO
os=$FOSSA64_SRC
dynamic_flags=$(cat "$os/src/mk/dynamic.flags")
src="$root/ports/cmatrix/upstream"
out="$root/build/cmatrix"
stage="$root/build/pkg/cmatrix-stage"
mkdir -p "$out" "$stage/usr/bin" "$stage/usr/share/licenses/cmatrix"
make -C "$root" ncurses
cc=${CC:-gcc}
"$cc" -std=gnu11 -O2 -ffreestanding -fno-builtin -fno-stack-protector -fPIC -m64 -mno-red-zone -U__linux__ -DFOSSA64 -DVERSION='"2.0"' -DEXCLUDE_CONFIG_H -DHAVE_NCURSES_H -DHAVE_UNISTD_H -DHAVE_TERMIOS_H -DHAVE_SYS_IOCTL_H -I"$os/src/build/ncurses/target/include" -I"$os/src/build/musl/sysroot/include" -isystem "$("$cc" -print-file-name=include)" -c "$src/cmatrix.c" -o "$out/cmatrix.o"
"$cc" $dynamic_flags -pie "$os/src/build/musl/sysroot/lib/Scrt1.o" "$out/cmatrix.o" -Wl,--start-group "$os/src/build/ncurses/target/lib/libncurses.a" "$os/src/build/musl/sysroot/lib/libc.so.1" -Wl,--end-group -lgcc -o "$out/cmatrix"
install -m 755 "$out/cmatrix" "$stage/usr/bin/cmatrix"
install -m 644 "$src/COPYING" "$stage/usr/share/licenses/cmatrix/COPYING"
