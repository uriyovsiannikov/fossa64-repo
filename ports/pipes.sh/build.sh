#!/bin/sh
set -eu
root=$FOSSA64_REPO
os=$FOSSA64_SRC
dynamic_flags=$(cat "$os/src/mk/dynamic.flags")
out="$root/build/pipes.sh"
stage="$root/build/pkg/pipes.sh-stage"
mkdir -p "$out" "$stage/usr/bin" "$stage/usr/share/licenses/pipes.sh"
make -C "$root" ncurses
cc=${CC:-gcc}
cflags="-std=c11 -O2 -D_DEFAULT_SOURCE -ffreestanding -fno-builtin -fno-stack-protector -fPIC -m64 -mno-red-zone -nostdinc -I$os/src/include -I$os/src/build/musl/sysroot/include -I$os/src/build/ncurses/target/include -isystem $($cc -print-file-name=include)"
$cc $cflags -c "$root/ports/pipes.sh/fossa64.c" -o "$out/pipes.o"
$cc $dynamic_flags -pie \
	"$os/src/build/musl/sysroot/lib/Scrt1.o" "$out/pipes.o" -Wl,--start-group "$os/src/build/ncurses/target/lib/libncurses.a" \
	"$os/src/build/musl/sysroot/lib/libc.so.1" -Wl,--end-group -lgcc -o "$out/pipes.sh"
install -m 755 "$out/pipes.sh" "$stage/usr/bin/pipes.sh"
install -m 644 "$root/ports/pipes.sh/upstream/LICENSE" "$stage/usr/share/licenses/pipes.sh/LICENSE"
