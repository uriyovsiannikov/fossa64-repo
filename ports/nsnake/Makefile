include ../../mk/port.mk
.PHONY: all
all:
	sh $(CURDIR)/build.sh
	$(MAKE) -C $(ROOT) pkg-from-stage PKG_NAME=nsnake PKG_VERSION=3.0.2 PKG_STAGE=$(ROOT)/build/pkg/nsnake-stage PKG_DESCRIPTION='Classic snake game for the terminal'
