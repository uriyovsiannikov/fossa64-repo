include ../../mk/port.mk
NAME := sysupgrade
VERSION := 1.1.0
DESCRIPTION := Signed Fossa64 kernel updater
STAGE := $(ROOT)/build/pkg/sysupgrade-stage

.PHONY: all clean

all:
	rm -rf "$(STAGE)"
	mkdir -p "$(STAGE)/usr/bin"
	sh "$(CURDIR)/build.sh" "$(STAGE)"
	$(MAKE) -C "$(ROOT)" pkg-from-stage PKG_NAME="$(NAME)" \
		PKG_VERSION="$(VERSION)" PKG_STAGE="$(STAGE)" \
		PKG_DESCRIPTION="$(DESCRIPTION)"

clean:
	rm -rf "$(STAGE)"
