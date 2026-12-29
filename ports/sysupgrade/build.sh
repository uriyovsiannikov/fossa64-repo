#!/bin/sh
set -eu
stage=$1
mkdir -p "$stage/usr/bin"
os=$FOSSA64_SRC
make -C "$os" src/build/coreutils/sysupgrade.elf
install -m 755 "$os/src/build/coreutils/sysupgrade.elf" "$stage/usr/bin/sysupgrade"
