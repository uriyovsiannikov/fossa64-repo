include ../../mk/port.mk
.PHONY: all
all:
	sh $(CURDIR)/build.sh
	$(MAKE) -C $(ROOT) pkg-from-stage PKG_NAME=xedit PKG_VERSION=1.2.4 PKG_STAGE=$(ROOT)/build/pkg/xedit-stage PKG_DESCRIPTION='Text editor for the X Window System'
