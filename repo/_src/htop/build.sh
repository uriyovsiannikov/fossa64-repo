#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../../../../.." && pwd)
make -C "$root" src/build/musl/sysroot/lib/libc.so.1
dynamic_flags=$(cat "$root/src/mk/dynamic.flags")
cc=${CC:-gcc}
source="$root/src/tools/pkg/repo/_src/htop"
out="$root/src/build/htop"
curses="$root/src/build/nano/ncurses"
libc="$root/src/build/musl/sysroot/lib"

mkdir -p "$out"
cd "$source"
# Reuse the upstream list of common sources and its portable platform backend.
files=$(sed -n '/^myhtopsources = /,/^[^[:space:]]/p; /^unsupported_platform_sources = /,/^[^[:space:]]/p' upstream/Makefile.am |
    awk '$1 ~ /\.c$/ { print $1 }')
set --
for file in htop.c $files; do
    case "$file" in
        unsupported/Platform.c) file=fossa64/Platform.c ;;
        unsupported/UnsupportedMachine.c) file=fossa64/Machine.c ;;
        unsupported/UnsupportedProcessTable.c) file=fossa64/ProcessTable.c ;;
        *) file=upstream/$file ;;
    esac
    object="$out/$(printf '%s' "${file%.c}" | tr / _).o"
    "$cc" -std=gnu11 -O2 -DNDEBUG -D_GNU_SOURCE -ffreestanding -fno-builtin -fno-stack-protector \
        -fPIC -m64 -mno-red-zone -U__linux__ -nostdinc \
        -Ifossa64 -Iupstream -Iupstream/unsupported -I"$root/src/include" \
        -I"$root/src/build/musl/sysroot/include" -I"$curses/include" \
        -isystem "$("$cc" -print-file-name=include)" -c "$file" -o "$object"
    set -- "$@" "$object"
done
"$cc" $dynamic_flags -pie "$libc/Scrt1.o" "$@" \
    -Wl,--start-group "$curses/lib/libncurses.a" "$libc/libc.so.1" \
    -Wl,--end-group -lgcc -o "$out/htop"
