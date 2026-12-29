include ../../mk/port.mk
.PHONY: all
all:
	sh $(CURDIR)/build.sh
	$(MAKE) -C $(ROOT) pkg-from-stage PKG_NAME=moon-buggy PKG_VERSION=1.1.1 PKG_STAGE=$(ROOT)/build/pkg/moon-buggy-stage PKG_DESCRIPTION='Text mode moon driving game'
