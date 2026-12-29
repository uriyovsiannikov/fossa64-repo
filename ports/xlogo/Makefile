include ../../mk/port.mk
.PHONY: all
all:
	sh $(CURDIR)/build.sh
	$(MAKE) -C $(ROOT) pkg-from-stage PKG_NAME=xlogo PKG_VERSION=1.0.7 PKG_STAGE=$(ROOT)/build/pkg/xlogo-stage PKG_DESCRIPTION='X Window System logo viewer'
