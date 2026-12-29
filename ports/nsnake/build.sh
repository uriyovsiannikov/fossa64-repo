#!/bin/sh
set -eu
root=$FOSSA64_REPO
os=$FOSSA64_SRC
dynamic_flags=$(cat "$os/src/mk/dynamic.flags")
out="$root/build/nsnake"
stage="$root/build/pkg/nsnake-stage"
mkdir -p "$out" "$stage/usr/bin" "$stage/usr/share/licenses/nsnake"
make -C "$root" ncurses
cc=${CC:-gcc}
cflags="-std=c11 -O2 -D_DEFAULT_SOURCE -ffreestanding -fno-builtin -fno-stack-protector -fPIC -m64 -mno-red-zone -nostdinc -I$os/src/include -I$os/src/build/musl/sysroot/include -I$os/src/build/ncurses/target/include -isystem $($cc -print-file-name=include)"
$cc $cflags -c "$root/ports/nsnake/fossa64.c" -o "$out/nsnake.o"
$cc $dynamic_flags -pie \
	"$os/src/build/musl/sysroot/lib/Scrt1.o" "$out/nsnake.o" -Wl,--start-group "$os/src/build/ncurses/target/lib/libncurses.a" \
	"$os/src/build/musl/sysroot/lib/libc.so.1" -Wl,--end-group -lgcc -o "$out/nsnake"
install -m 755 "$out/nsnake" "$stage/usr/bin/nsnake"
install -m 644 "$root/ports/nsnake/upstream/COPYING" "$stage/usr/share/licenses/nsnake/COPYING"
