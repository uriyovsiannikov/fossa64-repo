XFCE_PORT := ports/xfce
XFCE_DIR := $(BUILD_DIR)/xfce
XFCE_RUNTIME := $(XFCE_DIR)/ld-fossa64.so.1
XFCE_TOOLS := $(XFCE_DIR)/startxfce4 $(XFCE_DIR)/iceauth
XFCE_SERVER := $(XFCE_DIR)/Xfossa
XFCE_CC := $(SYSROOT)/bin/musl-gcc
XFCE_VERSION := 4.20.0
XFCE_PACKAGE := $(ARCHIVES)/xfce-$(XFCE_VERSION).spkg
XFCE_LIBS := $(ARCHIVES)/xfce-runtime-$(XFCE_VERSION).spkg

.PHONY: xfce-deps xorg
xfce-deps: $(XFCE_DIR)/sysroot.ready
xorg: $(XFCE_SERVER) $(XFCE_RUNTIME)

$(XFCE_DIR):
	mkdir -p "$@"

$(XFCE_DIR)/sysroot.ready: $(XFCE_PORT)/sources $(XFCE_PORT)/fetch.py | $(XFCE_DIR)
	python3 $(XFCE_PORT)/fetch.py
	touch "$@"

$(XFCE_RUNTIME): $(XFCE_PORT)/loader.sh $(XFCE_PORT)/loader.patch $(XFCE_PORT)/desktop.patch \
		$(LIBC_ARCHIVE) | $(XFCE_DIR)
	+sh $(XFCE_PORT)/loader.sh

$(XFCE_SERVER): $(XFCE_DIR)/sysroot.ready $(XFCE_PORT)/xserver.sh \
		$(XFCE_PORT)/xserver.patch $(XFCE_PORT)/fossa.c $(LIBC_ARCHIVE) $(SHARED_LIBC)
	bash $(XFCE_PORT)/xserver.sh

$(XFCE_DIR)/core.ready: $(XFCE_DIR)/sysroot.ready $(XFCE_PORT)/core.py $(LIBC_ARCHIVE) $(SHARED_LIBC)
	python3 $(XFCE_PORT)/core.py
	touch "$@"

$(XFCE_DIR)/xfce4-terminal: $(XFCE_DIR)/core.ready $(XFCE_PORT)/terminal.sh \
		$(XFCE_PORT)/terminal.patch $(LIBC_ARCHIVE) $(SHARED_LIBC)
	bash $(XFCE_PORT)/terminal.sh

$(XFCE_TOOLS): $(XFCE_DIR)/%: $(XFCE_PORT)/%.c $(LIBC_ARCHIVE) $(SHARED_LIBC) | $(XFCE_DIR)
	$(XFCE_CC) -O2 -Wall -Wextra -Werror "$<" -o "$@"

XFCE_USR := $(XFCE_DIR)/sysroot/usr
$(XFCE_DIR)/libgiofossa.so: $(XFCE_PORT)/monitor.c $(XFCE_DIR)/sysroot.ready \
		$(LIBC_ARCHIVE) $(SHARED_LIBC)
	tar -C $(XFCE_DIR) -xf $(XFCE_DIR)/glib-2.84.4.tar.xz \
		glib-2.84.4/gio/glocalfilemonitor.h glib-2.84.4/gio/gunixmounts.h
	$(XFCE_CC) -O2 -fPIC -shared -Wall -Wextra -Werror -I$(XFCE_DIR)/glib-2.84.4/gio \
		-I$(XFCE_USR)/include/glib-2.0 -I$(XFCE_USR)/lib/glib-2.0/include \
		-L$(XFCE_USR)/lib "$<" -lgio-2.0 -lgobject-2.0 -lglib-2.0 -o "$@"

$(XFCE_DIR)/stage.ready: $(XFCE_SERVER) $(XFCE_TOOLS) $(XFCE_DIR)/xfce4-terminal \
		$(XFCE_DIR)/libgiofossa.so $(XFCE_RUNTIME) \
		$(XFCE_PORT)/stage.py $(XFCE_PORT)/session.conf $(XFCE_PORT)/fonts.conf \
		$(XFCE_PORT)/panel.xml $(XFCE_PORT)/port.mk
	python3 $(XFCE_PORT)/stage.py
	touch "$@"

$(XFCE_LIBS): $(XFCE_DIR)/stage.ready $(BUILD_DIR)/pkg/pkg-build
	$(BUILD_DIR)/pkg/pkg-build xfce-runtime $(XFCE_VERSION) $(XFCE_DIR)/stage/xfce-runtime $@ \
		'Fossa64 shared loader, GTK, X11 libraries and fonts for Xfce'

$(XFCE_PACKAGE): $(XFCE_DIR)/stage.ready $(XFCE_LIBS) $(BUILD_DIR)/pkg/pkg-build
	$(BUILD_DIR)/pkg/pkg-build xfce $(XFCE_VERSION) $(XFCE_DIR)/stage/xfce $@ \
		'Xfce desktop with X.Org, Thunar and Terminal (requires xfce-runtime)'

.PHONY: xfce-iso run-xfce xfce-check xfce-pkg-check
xfce-iso run-xfce xfce-check xfce-pkg-check: $(XFCE_PACKAGE) $(BUILD_DIR)/pkg/pkg-host
	+$(MAKE) -C "$(OS)" -f Makefile -f "$(CURDIR)/$(XFCE_PORT)/image.mk" \
		FOSSA64_REPO="$(CURDIR)" XFCE_ARCHIVES="$(abspath $(XFCE_LIBS) $(XFCE_PACKAGE))" port-$@
