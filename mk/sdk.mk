# The target SDK stays in the OS tree. Package products stay in this tree.
OS_BUILD := $(OS)/src/build
SYSROOT := $(OS_BUILD)/musl/sysroot
LIBC_BUILD_DIR := $(SYSROOT)/lib
LIBC_ARCHIVE := $(LIBC_BUILD_DIR)/libc.a
SHARED_LIBC := $(LIBC_BUILD_DIR)/libc.so.1
DYNAMIC_CRT := $(LIBC_BUILD_DIR)/Scrt1.o
NCURSES_DIR := $(OS_BUILD)/ncurses/target
NCURSES_ARCHIVE := $(NCURSES_DIR)/lib/libncurses.a
NCURSES_LICENSE := $(OS_BUILD)/ncurses/deps/ncurses-6.5/COPYING
LINK_FLAGS = $(file <$(OS)/src/mk/dynamic.flags)
DYNAMIC_FLAGS = $(LINK_FLAGS) -pie
DYNAMIC_EXEC_FLAGS = $(LINK_FLAGS) -no-pie
LIBC_CFLAGS := -D_GNU_SOURCE= -std=c11 -O2 -ffreestanding -fno-builtin -fno-stack-protector \
	-fPIC -m64 -mno-red-zone -Wall -Wextra -Werror -nostdinc -I$(OS)/src/include \
	-isystem $(SYSROOT)/include -I$(OS)/src/user/thirdparty/musl/fossa64/overlay \
	-isystem $(shell $(CC) -print-file-name=include) -ffile-prefix-map=$(OS)=. -ffile-prefix-map=$(CURDIR)=.

.PHONY: sdk ncurses target-tls
sdk:
	@test -f "$(OS)/src/mk/dynamic.flags" || { echo 'Set FOSSA64_SRC to the Fossa64 checkout' >&2; exit 2; }
	+$(MAKE) -C "$(OS)" musl
ncurses: sdk
	+$(MAKE) -C "$(OS)" src/build/ncurses/target/lib/libncurses.a
target-tls: sdk
	+$(MAKE) -C "$(OS)" src/build/mbedtls/.pkg-ready

$(LIBC_ARCHIVE) $(SHARED_LIBC) $(DYNAMIC_CRT): | sdk
	@test -s $@
$(NCURSES_ARCHIVE) $(NCURSES_LICENSE): | ncurses
	@test -s $@
$(BUILD_DIR):
	mkdir -p $@
