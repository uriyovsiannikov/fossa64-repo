include ../../mk/port.mk
.PHONY: all
all:
	sh $(CURDIR)/build.sh
	$(MAKE) -C $(ROOT) pkg-from-stage PKG_NAME=cmatrix PKG_VERSION=2.0.1 PKG_STAGE=$(ROOT)/build/pkg/cmatrix-stage PKG_DESCRIPTION='Matrix rain terminal animation'
