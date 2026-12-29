# GNU nano on Fossa64

The `nano` package compiles sources from `ports/nano/upstream/src`
with the native libc runtime and installs the resulting program as
`/usr/bin/nano`. Install it with `pkg add nano`. Run `nano /tmp/example.txt`;
Ctrl-O writes the file, Enter confirms its name, and Ctrl-X exits.

The Fossa64 SDK builds the same ncurses library used by the installer.
Its pinned archive and source information are in `src/user/thirdparty/ncurses`
in the OS checkout. The port installs the ncurses license next to nano's.
Generated editor files stay in `build/nano/` in the package repository.

The fixed port configuration avoids gnulib/autotools bootstrapping of the nano
Git checkout. Embedded xterm, vt100 and linux terminfo entries avoid requiring
an on-disk terminfo database. TERM defaults to xterm because native exec
currently supplies an empty environment. Both the native console and xterm
PTYs expose the termios operations needed by ncurses.

This is a byte-oriented build: UTF-8, localization, syntax highlighting,
nanorc parsing, file browser and external spell checking are disabled.
Literal search works; libc does not implement regular expressions and nano
reports an error when regex search is requested. File timestamp restoration
is unsupported. Native console termios supports canonical/echo versus raw
input; PTYs have their existing, more complete behavior.

`make nano-qemu-test` boots a private copy of the root image, edits and saves a
file, reopens and changes it, then verifies its contents with cat. The normal
root image is not modified by the test.
