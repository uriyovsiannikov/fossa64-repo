include ../../mk/port.mk
.PHONY: all
all:
	sh $(CURDIR)/build.sh
	$(MAKE) -C $(ROOT) pkg-from-stage PKG_NAME=hexedit PKG_VERSION=1.0.0 PKG_STAGE=$(ROOT)/build/pkg/hexedit-stage PKG_DESCRIPTION='Terminal hexadecimal file editor'
