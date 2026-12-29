#!/bin/sh
set -eu
root=$FOSSA64_REPO
os=$FOSSA64_SRC
dynamic_flags=$(cat "$os/src/mk/dynamic.flags")
src="$root/ports/xload/upstream"
out="$root/build/x11/clients/xload-port"
stage="$root/build/pkg/xload-stage"
cc=${CC:-gcc}
make -C "$root" build/x11/.apps-ready
mkdir -p "$out" "$stage/usr/bin" "$stage/usr/share/licenses/xload" "$stage/usr/share/X11/app-defaults"
cflags="-std=gnu11 -O2 -ffreestanding -fno-builtin -fno-strict-aliasing -fno-stack-protector -fno-pic -fno-pie -m64 -mno-red-zone -DFOSSA64 -D_CONST_X_STRING -I$os/src/include -I$os/src/build/musl/sysroot/include -I$root/build/x11/prefix/include -I$root/build/x11/libX11/include -I$src -isystem $($cc -print-file-name=include) -idirafter /usr/include"
$cc $cflags -DPACKAGE_STRING='"xload 1.1.4"' -c "$src/xload.c" -o "$out/xload.o"
$cc $cflags -I"$root/ports/xload" -c "$root/ports/xload/fossa64_load.c" -o "$out/fossa64_load.o"
$cc $dynamic_flags -no-pie \
	"$os/src/build/musl/sysroot/lib/Scrt1.o" "$out/xload.o" "$out/fossa64_load.o" -L"$root/build/x11/prefix/lib" \
	-Wl,--start-group -lXaw7 -lXpm -lXmu -lXt -lSM -lICE -lXext -lX11 -lxcb -lXau \
	"$root/build/x11/prefix/lib/libi18n.a" "$os/src/build/musl/sysroot/lib/libc.so.1" -Wl,--end-group -lgcc -o "$out/xload"
install -m 755 "$out/xload" "$stage/usr/bin/xload"
install -m 644 "$src/COPYING" "$stage/usr/share/licenses/xload/COPYING"
install -m 644 "$src/app-defaults/XLoad" "$stage/usr/share/X11/app-defaults/XLoad"
