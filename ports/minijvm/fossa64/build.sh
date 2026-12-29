#!/bin/sh
set -eu
src=$1
build=$2
cc=$3
libc=$4
crt=$5
shift 5
x11=$1
mesa=$2
shift 2
mkdir -p "$build"

# Compile with SSE for Java floating-point bytecodes.
gcc_headers=$("$cc" -print-file-name=include)
set -- "$@" "$src/vendor/utils/sljit/sljitLir.c" "$src/vendor/main.c" "$src/fossa64/"*.c "$src/fossa64/context.S"
for input in "$src/vendor/jvm/"*.c "$src/vendor/utils/"*.c; do
    case "$input" in
        */jdwp.c|*/tinycthread.c) ;;
        *) set -- "$@" "$input" ;;
    esac
done
"$cc" -std=gnu11 -O2 -ffreestanding -fno-builtin -fno-strict-aliasing \
    -fwrapv -fno-pic -fno-pie -fno-stack-protector -mno-red-zone \
    -nostdinc -I$FOSSA64_SRC/src/build/musl/sysroot/include -isystem "$gcc_headers" -idirafter /usr/include \
    -I"$src/vendor/utils/sljit" -I"$src/vendor/jvm" -I"$src/vendor/utils" -I"$x11/include" -I"$mesa/include" \
    -I$FOSSA64_SRC/src/user/thirdparty/mbedtls/include -I$FOSSA64_SRC/src/user/thirdparty/mbedtls/fossa64 \
    -DMBEDTLS_CONFIG_FILE='"fossa64_mbedtls_config.h"' \
    -Iports/twm/deps/libz -DFOSSA64 -DMINIZ_NO_TIME \
    $(cat "$FOSSA64_SRC/src/mk/dynamic.flags") -no-pie \
    -Wl,--wrap=malloc -Wl,--wrap=calloc -Wl,--wrap=realloc -Wl,--wrap=free \
    "$crt" -Wl,--start-group "$@" "$libc" \
    -Wl,--end-group -lgcc -o "$build/java"
