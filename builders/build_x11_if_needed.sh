#!/bin/sh
set -eu

root=$FOSSA64_REPO
os=$FOSSA64_SRC
stamp="$root/build/x11/.apps-input.sha256"
tmp="$stamp.tmp.$$"
link_stamp="$stamp.link"
link_tmp="$link_stamp.tmp.$$"
trap 'rm -f "$tmp" "$link_tmp"' EXIT HUP INT TERM
mkdir -p "$root/build/x11"
# Separate make processes share the same Autoconf work directories and stamps.
# Hold the lock through both fingerprinting and publication of the build.
exec 9>"$root/build/x11/.build.lock"
flock 9

{
	find \
		"$root/ports/twm/deps/libXau" \
		"$root/ports/twm/deps/libxcb" \
		"$root/ports/twm/deps/libX11" \
		"$root/ports/twm/deps/libXext" \
		"$root/ports/twm/deps/libICE" \
		"$root/ports/twm/deps/libSM" \
		"$root/ports/twm/deps/libXt" \
		"$root/ports/twm/deps/libXmu" \
		"$root/ports/twm/deps/libXpm" \
		"$root/ports/twm/deps/libXaw" \
		"$root/ports/twm/deps/libxtrans" \
		"$root/ports/twm/deps/xcb-proto" \
		"$root/ports/twm/deps/libXfixes-6.0.2" \
		"$root/ports/twm/deps/libXi-1.8.4" \
		"$root/ports/twm/deps/libpng" \
		"$root/ports/twm/deps/libz" \
		"$root/ports/twm/deps/freetype" \
		"$root/ports/twm/deps/libjpeg-turbo" \
		"$root/ports/twm/deps/imlib2" \
		"$root/ports/twm/twm" \
		"$root/ports/twm/xterm" \
		"$root/ports/twm/feh" \
		"$os/src/build/musl/sysroot/include" \
		"$os/src/build/ncurses/target/include" \
		"$os/src/include/abi" \
		"$root/builders/build_x11_if_needed.sh" \
		"$root/builders/build_x11_apps.sh" \
		"$root/builders/build_feh.sh" \
		"$root/mk/ports.mk" "$root/mk/sdk.mk" \
		"$os/src/mk/dynamic.flags" \
		-type d \( -name .git -o -name __pycache__ \) -prune -o -type f ! -name '*.pyc' -print0 2>/dev/null | sort -z | xargs -0 sha256sum
} | sha256sum | cut -d ' ' -f 1 > "$tmp"

# Implementation changes in libc/zlib require relinking, not reconfiguring
# every X11 dependency. Public headers remain part of the source fingerprint.
sha256sum "$os/src/build/musl/sysroot/lib/libc.so.1" "$os/src/build/musl/sysroot/lib/Scrt1.o" \
    "$root/build/libz/libz.a" "$os/src/build/ncurses/target/lib/libncurses.a" \
    "$os/src/mk/dynamic.flags" > "$link_tmp"

mode=full
if [ -f "$stamp" ] && cmp -s "$tmp" "$stamp" &&
	[ -x "$root/build/tinyx/target/kdrive/fossa64/X" ] &&
	[ -x "$root/build/x11/twm/src/twm" ] &&
	[ -x "$root/build/x11/xterm/xterm" ] &&
	[ -x "$root/build/x11/feh/src/feh" ]; then
	if [ -f "$link_stamp" ] && cmp -s "$link_tmp" "$link_stamp"; then
		echo "X11 inputs unchanged; reusing existing applications"
		exit 0
	fi
	mode=relink
fi

echo "X11: $mode build"
if sh "$root/builders/build_x11_apps.sh" "$mode"; then
	mv "$tmp" "$stamp"
	mv "$link_tmp" "$link_stamp"
else
	rm -f "$tmp"
	exit 1
fi
