#!/bin/sh
set -eu
root=$FOSSA64_REPO
os=$FOSSA64_SRC
dynamic_flags=$(cat "$os/src/mk/dynamic.flags")
src="$root/ports/moon-buggy/upstream"
out="$root/build/moon-buggy"
stage="$root/build/pkg/moon-buggy-stage"
make -C "$root" ncurses
cc=${CC:-gcc}
mkdir -p "$out" "$stage/usr/bin" "$stage/usr/share/licenses/moon-buggy"
sed -f "$src/text2c.sed" "$src/COPYING" > "$out/copying.h"
sed -n -f "$src/img.sed" "$src/car.img" > "$out/buggy.h"
cflags="-std=gnu11 -O2 -DNDEBUG -D_DEFAULT_SOURCE -D_POSIX_SAVED_IDS -DRETSIGTYPE=void -DHAVE_ERRNO_H=1 -DHAVE_SYS_SELECT_H=1 -DVERSION=\"1.1.0\" -ffreestanding -fno-builtin -fno-stack-protector -fPIC -m64 -mno-red-zone -nostdinc -I$os/src/include -I$os/src/build/musl/sysroot/include -I$os/src/user/thirdparty/musl/fossa64/overlay -I$os/src/build/ncurses/target/include -I$out -I$src"
files='main mode title pager game level ground buggy laser meteor highscore realname queue vclock date persona signal keyboard terminal cursor random error xmalloc xstrdup hpath'
set --
for file in $files; do
	$cc $cflags -isystem "$($cc -print-file-name=include)" -DSCORE_DIR='"/tmp"' -c "$src/$file.c" -o "$out/$file.o"
	set -- "$@" "$out/$file.o"
done
$cc $dynamic_flags -pie \
	"$os/src/build/musl/sysroot/lib/Scrt1.o" "$@" -Wl,--start-group "$os/src/build/ncurses/target/lib/libncurses.a" \
	"$os/src/build/musl/sysroot/lib/libc.so.1" -Wl,--end-group -lgcc -o "$out/moon-buggy"
install -m 755 "$out/moon-buggy" "$stage/usr/bin/moon-buggy"
install -m 644 "$src/COPYING" "$stage/usr/share/licenses/moon-buggy/COPYING"
