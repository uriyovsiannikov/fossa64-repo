#!/bin/sh
set -eu

root=$FOSSA64_REPO
os=$FOSSA64_SRC
. "$os/src/tools/builders/build_helpers.sh"
if [ "${1:-full}" = libraries ]; then
    mkdir -p "$root/build/x11"
    exec 9>"$root/build/x11/.build.lock"
    flock 9
fi
prefix="$root/build/x11/prefix"
host_cc=${CC:-gcc}
build_triplet=$(sh "$root/ports/twm/deps/libX11/config.guess")
gcc_include=$($host_cc -print-file-name=include)
common_c='-D_POSIX_C_SOURCE=200809L -D_BSD_SOURCE -std=c11 -O2 -ffreestanding -fno-builtin -fno-stack-protector -fno-pic -fno-pie -m64 -mno-red-zone'
common_c="$common_c -ffile-prefix-map=$root=. -ffile-prefix-map=$os=."
common_cpp="-DFOSSA64 -nostdinc -I$gcc_include -I$os/src/build/musl/sysroot/include -I$prefix/include -I$root/ports/twm/deps/libX11/include -I$root/build/x11/libX11/include -I$root/ports/twm/deps/libxtrans -idirafter /usr/include"
pkg_path="$prefix/lib/pkgconfig:$prefix/share/pkgconfig:/usr/share/pkgconfig:/usr/lib64/pkgconfig"
export PKG_CONFIG_PATH=$pkg_path PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig:$prefix/share/pkgconfig:/usr/share/pkgconfig:/usr/lib64/pkgconfig"

if [ "${1:-full}" = relink ]; then
    rm -f "$root/build/x11/twm/src/twm" \
        "$root/build/x11/xterm/xterm" "$root/build/x11/feh/src/feh"
    build_component "PKG twm" meson compile -C "$root/build/x11/twm"
    build_component "PKG xterm link" make -C "$root/build/x11/xterm" -j2 \
        LIBS="-Wl,--start-group $os/src/build/musl/sysroot/lib/libc.so.1 $prefix/lib/libi18n.a -lXaw7 -lXmu -lXt -lSM -lICE -lXext -lX11 -lxcb -lXau -lXpm $os/src/build/ncurses/target/lib/libncurses.a -Wl,--end-group -lgcc"
    sh "$root/builders/build_feh.sh" relink
    exit 0
fi

# Autotools does not track compiler flags or resource prefix changes.
# Invalidate its generated objects on a full build under the X11 lock.
for dir in "$root"/src/build/x11/libX* "$root"/src/build/x11/libICE \
    "$root"/src/build/x11/libSM "$root"/src/build/x11/libxcb; do
    [ -d "$dir" ] || continue
    find "$dir" -type f \( -name '*.o' -o -name '*.lo' \) -delete
done

build_autotools() {
	name=$1
	shift
	source="$root/ports/twm/deps/$name"
	dir="$root/build/x11/$name"
	mkdir -p "$dir"
	cd "$dir"
	CPPFLAGS="$common_cpp -I$source/include" CFLAGS="$common_c" \
		build_component "LIB $name configure" "$source/configure" --build="$build_triplet" --host=x86_64-elf --prefix="$prefix" \
		--disable-shared --enable-static --disable-docs --disable-specs \
		--disable-tcp-transport "$@"
	# Keep libtool and pkg-config pointed at the local staging directory.
	# Expand only the definitions that the guest uses for resource lookup.
	case "$name" in
		libXt)
			sed -i "s|\"$prefix/|\"/usr/|g" config.h
			sed -i '/^XFILESEARCHPATHDEFAULT =/ {
				s|$(sysconfdir)|/etc|g
				s|$(datadir)|/usr/share|g
				s|$(libdir)|/usr/lib|g
			}
			/^ERRORDB_DEFINES =/s|$(ERRORDBDIR)|/usr/share/X11|' src/Makefile ;;
		libXmu) sed -i '/^BITMAP_DEFINES =/s|$(includedir)|/usr/include|' src/Makefile ;;
		libXaw) sed -i '/-DPROJECT_ROOT=/s|$(prefix)|/usr|' src/Makefile ;;
	esac
	build_component "LIB $name" make -j2 \
		ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
	build_component "LIB $name install" make install \
		ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
}

mkdir -p "$prefix"
test -f "$prefix/share/pkgconfig/xproto.pc" || {
	echo "xorgproto must be installed before building X11 clients" >&2
	exit 1
}

mkdir -p "$root/build/x11/xcb-proto"
cd "$root/build/x11/xcb-proto"
CPPFLAGS="$common_cpp" CFLAGS="$common_c" \
build_component "LIB xcb-proto configure" "$root/ports/twm/deps/xcb-proto/configure" --build="$build_triplet" --host=x86_64-elf --prefix="$prefix"
build_component "LIB xcb-proto" make -j2 \
	ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
build_component "LIB xcb-proto install" make install \
	ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true

ac_cv_func_explicit_bzero=no build_autotools libXau --disable-xthreads

# libxcb uses a single-thread compatibility header and local Unix sockets.
install -D -m 644 \
	"$root/ports/twm/deps/libxcb/pthread-stubs.pc" \
	"$prefix/lib/pkgconfig/pthread-stubs.pc"
mkdir -p "$root/build/x11/libxcb"
cd "$root/build/x11/libxcb"
xcb_cpp="-DFOSSA64 -nostdinc -I$os/src/build/musl/sysroot/include -I$root/ports/twm/deps/libxcb/include -I$root/ports/twm/deps/libxcb/src -I$root/ports/twm/deps/libXau/include -I$prefix/include -isystem $gcc_include -idirafter /usr/include"
CPPFLAGS="$xcb_cpp" CFLAGS="$common_c" \
	build_component "LIB libxcb configure" "$root/ports/twm/deps/libxcb/configure" --build="$build_triplet" --host=x86_64-elf --prefix="$prefix" \
	--disable-shared --enable-static --disable-devel-docs
build_component "LIB libxcb" make -j2 ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
build_component "LIB libxcb install" make install ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true

mkdir -p "$root/build/x11/libX11"
cd "$root/build/x11/libX11"
x11_cpp="$common_cpp -I$root/ports/twm/deps/libX11/src -I$root/ports/twm/deps/libxcb/include -I$root/ports/twm/deps/libxcb/src"
ac_cv_func_dlopen=no CPPFLAGS="$x11_cpp" CFLAGS="$common_c" \
	build_component "LIB libX11 configure" "$root/ports/twm/deps/libX11/configure" --build="$build_triplet" --host=x86_64-elf --prefix="$prefix" \
	--disable-shared --enable-static --disable-xthreads \
	--disable-thread-safety-constructor --disable-xf86bigfont
# Autoconf shares one prefix between staged install paths and the resource
# names compiled into Xlib. Only the latter should refer to the guest.
sed -i "s|\"$prefix/|\"/usr/|g" src/config.h
build_component "LIB libX11" make -j2 X11_DATADIR=/usr/share/X11 \
	ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
build_component "LIB libX11 install" make install \
	ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
install -D -m 644 src/xlibi18n/.libs/libi18n.a "$prefix/lib/libi18n.a"

build_autotools libXext
ac_cv_func_arc4random_buf=no ac_cv_func_getentropy=no \
	build_autotools libICE
ac_cv_func_uuid_create=no build_autotools libSM
build_autotools libXt
build_autotools libXmu
build_autotools libXfixes-6.0.2
build_autotools libXi-1.8.4

mkdir -p "$root/build/x11/libXpm"
cd "$root/build/x11/libXpm"
CPPFLAGS="$common_cpp -I$root/ports/twm/deps/libXpm/include" CFLAGS="$common_c" \
	ac_cv_func_closefrom=no ac_cv_func_close_range=no \
	build_component "LIB libXpm configure" "$root/ports/twm/deps/libXpm/configure" --build="$build_triplet" --host=x86_64-elf --prefix="$prefix" \
	--disable-shared --enable-static --disable-docs --disable-specs
build_component "LIB libXpm" make -j2 -C src \
	ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
build_component "LIB libXpm install" make -C src install \
	ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
install -D -m 644 xpm.pc "$prefix/lib/pkgconfig/xpm.pc"
install -D -m 644 "$root/ports/twm/deps/libXpm/include/X11/xpm.h" "$prefix/include/X11/xpm.h"

build_autotools libXaw
ln -sf libXaw7.a "$prefix/lib/libXaw.a"

if [ "${1:-full}" = libraries ]; then
    exit 0
fi

# twm's Meson port links the same static libraries and the freestanding CRT.
if [ -f "$root/build/x11/twm/build.ninja" ]; then
	build_component "PKG twm configure" meson setup --reconfigure "$root/build/x11/twm" "$root/ports/twm/twm" \
		--prefix="$prefix" --buildtype=release
else
	build_component "PKG twm configure" meson setup "$root/build/x11/twm" "$root/ports/twm/twm" \
		--prefix="$prefix" --buildtype=release
fi
build_component "PKG twm" meson compile -C "$root/build/x11/twm"

# The Fossa64 xtermcap.h port only declares the termcap API.
# Use POSIX termios. Disable session accounting: the target libc provides
# utmp declarations and stubs, but the OS has no utmp or lastlog service.
mkdir -p "$root/build/x11/xterm"
cd "$root/build/x11/xterm"
xterm_cpp="-DFOSSA64 -D_POSIX_C_SOURCE=200809L -DUSE_TERMIOS -DUSE_POSIX_TERMIOS -DUSE_POSIX_WAIT -DDISABLE_SETUID -nostdinc -I$os/src/build/musl/sysroot/include -isystem $gcc_include -I$os/src/build/ncurses/target/include -I$root/ports/twm/xterm -I$prefix/include -I$root/ports/twm/deps/libX11/include -I$root/build/x11/libX11/include -I$root/ports/twm/deps/libxtrans -idirafter /usr/include"
xterm_ld="$(cat "$os/src/mk/dynamic.flags") -no-pie -L$prefix/lib -Wl,--build-id=none -Wl,-z,noexecstack $os/src/build/musl/sysroot/lib/Scrt1.o $os/src/build/musl/sysroot/lib/libc.so.1 $prefix/lib/libi18n.a"
CPPFLAGS="$xterm_cpp" CFLAGS="$common_c" LDFLAGS="$xterm_ld" \
	LIBS="-Wl,--start-group -lXaw -lXmu -lXt -lSM -lICE -lXext -lX11 -lxcb -lXau -lXpm $os/src/build/ncurses/target/lib/libncurses.a $os/src/build/musl/sysroot/lib/libc.so.1 -Wl,--end-group -lgcc" \
	ac_cv_func_tigetstr=no cf_cv_have_utmp=no cf_cv_path_lastlog=no \
	build_component "PKG xterm configure" "$root/ports/twm/xterm/configure" --build="$build_triplet" --host=x86_64-elf --prefix=/usr \
	--disable-freetype --without-xinerama --disable-imake --disable-man-pages --disable-setuid --disable-luit \
	--disable-tek4014 --disable-wide-chars --disable-openpty --disable-regex \
	--disable-tcap-query --disable-tcap-fkeys --disable-pty-handshake \
	--with-app-defaults=/etc/X11/app-defaults
rm -f xterm ./*.o
build_component "PKG xterm" make -j2 LIBS="-Wl,--start-group $os/src/build/musl/sysroot/lib/libc.so.1 $prefix/lib/libi18n.a -lXaw7 -lXmu -lXt -lSM -lICE -lXext -lX11 -lxcb -lXau -lXpm $os/src/build/ncurses/target/lib/libncurses.a -Wl,--end-group -lgcc"

sh "$root/builders/build_feh.sh"
