#!/bin/sh
set -eu
stage=$1
os=$FOSSA64_SRC
make -C "$os" src/build/kernel-boot.elf src/build/initramfs.cpio
mkdir -p "$stage/opt/os-kernel"
install -m 644 "$os/src/build/kernel-boot.elf" "$stage/opt/os-kernel/kernel.elf"
install -m 644 "$os/src/build/initramfs.cpio" "$stage/opt/os-kernel/init.cpi"
