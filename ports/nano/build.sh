#!/bin/sh
set -eu
root=$FOSSA64_REPO
os=$FOSSA64_SRC
dynamic_flags=$(cat "$os/src/mk/dynamic.flags")
cc=${CC:-gcc}
port="$root/ports/nano/upstream"
out="$root/build/nano"
mkdir -p "$out/app"
cflags='-D_GNU_SOURCE -O2 -std=gnu11 -ffreestanding -fno-builtin -fno-stack-protector -fPIC -m64 -mno-red-zone'
cppflags="-nostdinc -I$os/src/build/musl/sysroot/include -isystem $($cc -print-file-name=include)"
cp "$port/config.h" "$out/app/config.h"
printf '#define REVISION "9.3 (Fossa64)"\n' > "$out/app/revision.h"
for source in "$port"/src/*.c; do
	name=$(basename "$source" .c)
	extra=
	if [ "$name" = nano ]; then extra=-Dmain=nano_main; fi
	"$cc" $cflags $cppflags -U__linux__ -DFOSSA64 -DHAVE_CONFIG_H $extra \
		-I"$out/app" -I"$os/src/build/ncurses/target/include" -c "$source" -o "$out/app/$name.o"
done
"$cc" $cflags $cppflags -c "$port/main.c" -o "$out/app/port_main.o"
"$cc" $dynamic_flags -pie "$os/src/build/musl/sysroot/lib/Scrt1.o" "$out"/app/*.o \
	-Wl,--start-group "$os/src/build/ncurses/target/lib/libncurses.a" "$os/src/build/musl/sysroot/lib/libc.so.1" \
	-Wl,--end-group -lgcc -o "$out/nano"
