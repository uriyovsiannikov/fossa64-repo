include ../../mk/port.mk
STAGE := $(FOSSA64_SRC)/src/build/weston/stage

.PHONY: all
all:
	+$(MAKE) -C "$(FOSSA64_SRC)" FOSSA64_REPO="$(ROOT)" src/build/weston/stage.ready
	+$(MAKE) -C "$(ROOT)" pkg-from-stage PKG_NAME=weston PKG_VERSION=10.0.1 \
		PKG_STAGE="$(STAGE)" PKG_DESCRIPTION='Weston desktop with Pixman and terminal'
