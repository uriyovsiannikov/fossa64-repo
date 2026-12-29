#!/bin/sh
set -eu
root=$FOSSA64_REPO
os=$FOSSA64_SRC
make -C "$root" sdk
dynamic_flags=$(cat "$os/src/mk/dynamic.flags")
out="$root/build/cowsay"
stage="$root/build/pkg/cowsay-stage"
mkdir -p "$out" "$stage/usr/bin" "$stage/usr/share/licenses/cowsay"
cc=${CC:-gcc}
"$cc" -std=c11 -O2 -ffreestanding -fno-builtin -fno-stack-protector -fPIC -m64 -mno-red-zone \
	-nostdinc -I"$os/src/include" -I"$os/src/build/musl/sysroot/include" \
	-isystem "$($cc -print-file-name=include)" -c "$root/ports/cowsay/fossa64.c" -o "$out/cowsay.o"
"$cc" $dynamic_flags -pie \
	"$os/src/build/musl/sysroot/lib/Scrt1.o" "$out/cowsay.o" "$os/src/build/musl/sysroot/lib/libc.so.1" -lgcc -o "$out/cowsay"
install -m 755 "$out/cowsay" "$stage/usr/bin/cowsay"
install -m 755 "$out/cowsay" "$stage/usr/bin/cowthink"
install -m 644 "$root/ports/cowsay/upstream/LICENSE.txt" "$stage/usr/share/licenses/cowsay/LICENSE.txt"
