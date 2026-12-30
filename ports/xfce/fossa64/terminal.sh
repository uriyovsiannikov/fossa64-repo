#!/bin/bash
# Keep VTE's emulator, input handling and child watch. Only the native
# PTY allocation and GLib child launch differ from the upstream build.
set -euo pipefail
port=$PWD/ports/xfce/fossa64
cd build/xfce
term=xfce4-terminal-1.1.3
rm -rf -- "$term"
cp -a "$port/../upstream/xfce4-terminal" "$term"
patch --batch -d "$term" -p1 < "$port/terminal.patch"

# The release tarball includes generated marshals and enum types.
cat >"$term/config.h" <<'CONFIG'
#define ENABLE_X11 1
#define HAVE_GDK_X11 1
#define HAVE_LIBX11 1
#define HAVE_CTYPE_H 1
#define HAVE_ERRNO_H 1
#define HAVE_LIMITS_H 1
#define HAVE_LOCALE_H 1
#define HAVE_PWD_H 1
#define HAVE_SIGNAL_H 1
#define HAVE_STDINT_H 1
#define HAVE_STDIO_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRINGS_H 1
#define HAVE_STRING_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_TIME_H 1
#define HAVE_UNISTD_H 1
#define HAVE_WCHAR_H 1
#define GETTEXT_PACKAGE "xfce4-terminal"
#define PACKAGE "xfce4-terminal"
#define PACKAGE_NAME "xfce4-terminal"
#define PACKAGE_VERSION "1.1.3"
#define VERSION PACKAGE_VERSION
#define PACKAGE_BUGREPORT "https://gitlab.xfce.org/apps/xfce4-terminal"
#define DATADIR "/usr/share"
#define HELPDIR "/usr/share/doc"
#define PACKAGE_LOCALE_DIR "/usr/share/locale"
CONFIG
sed 's/@TERMINAL_VERSION_DBUS@/5/g' "$term/terminal/terminal-config.h.in" >"$term/terminal/terminal-config.h"
u=$PWD/core/usr
"$FOSSA64_SRC/src/build/musl/sysroot/bin/musl-gcc" -O2 -DHAVE_CONFIG_H -I"$term" -I"$term/terminal" \
    -I"$u/include" -I"$u/include"/{gtk-3.0,glib-2.0,gio-unix-2.0,cairo,pango-1.0,atk-1.0,gdk-pixbuf-2.0,harfbuzz,vte-2.91} \
    -I"$u/include/xfce4" -I"$u/include/xfce4"/{libxfce4ui-2,libxfce4kbd-private-3,xfconf-0} \
    -I"$u/lib/glib-2.0/include" -L"$u/lib" "$XFCE_LOADER_FLAG" -Wl,--allow-shlib-undefined \
    "$term"/terminal/*.c -o xfce4-terminal -lxfce4kbd-private-3 -lxfce4ui-2 -lxfce4util \
    -lxfconf-0 -lpcre2-8 -lvte-2.91 -lgtk-3 -lgdk-3 -lgdk_pixbuf-2.0 -latk-1.0 \
    -lpango-1.0 -lcairo -lX11 -lgio-2.0 -lgobject-2.0 -lglib-2.0 -Wl,--no-as-needed -lunwind
strip xfce4-terminal
