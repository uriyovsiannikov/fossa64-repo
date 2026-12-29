# share format parsing and the public ABI with the native pkg client
PKG_DIR := $(OS)/src/user/pkg
PKG_COMMON := $(addprefix $(PKG_DIR)/,format.c sha256.c io.c)
PKG_HEADERS := $(wildcard $(PKG_DIR)/*.h)
HOST_CLIENT := $(addprefix $(PKG_DIR)/,pkg.c http.c tls.c) $(PKG_COMMON)
TLS := $(OS)/src/user/thirdparty/mbedtls
TLS_FLAGS := -I$(TLS)/include -I$(TLS)/fossa64 -DMBEDTLS_CONFIG_FILE='"fossa64_mbedtls_config.h"'
HOST_FLAGS := -std=c11 -O2 -g -Wall -Wextra -Werror -D_POSIX_C_SOURCE=200809L \
	-DPKG_HOST -I$(PKG_DIR) -ffile-prefix-map=$(OS)=. -ffile-prefix-map=$(CURDIR)=.
HOST_TLS := $(addprefix build/mbedtls-host/,libmbedtls.a libmbedx509.a libmbedcrypto.a)
tools: build/pkg/pkg-host build/pkg/pkg-server build/pkg/pkg-build

.PHONY: host-tls
host-tls:
	sh "$(OS)/src/tools/builders/build_mbedtls.sh" host "$(CURDIR)/build/mbedtls-host"
$(HOST_TLS): | host-tls
	@test -s $@

build/pkg/pkg-host: $(HOST_CLIENT) $(PKG_HEADERS) $(HOST_TLS) mk/host.mk
	mkdir -p $(@D)
	$(HOST_CC) $(HOST_FLAGS) $(TLS_FLAGS) $(HOST_CLIENT) $(HOST_TLS) -o $@

build/pkg/pkg-server: server/server.c $(PKG_COMMON) $(PKG_DIR)/tls.c $(PKG_HEADERS) $(HOST_TLS) mk/host.mk
	mkdir -p $(@D)
	$(HOST_CC) $(HOST_FLAGS) $(TLS_FLAGS) $(filter %.c,$^) $(HOST_TLS) -o $@

build/pkg/pkg-build: build.c $(PKG_COMMON) $(PKG_HEADERS) mk/host.mk
	mkdir -p $(@D)
	$(HOST_CC) $(HOST_FLAGS) $(filter %.c,$^) -o $@

pkg-from-stage: build/pkg/pkg-build
	@test -n "$(PKG_NAME)" -a -n "$(PKG_VERSION)" -a -n "$(PKG_STAGE)" || \
		{ echo 'pkg-from-stage requires PKG_NAME, PKG_VERSION and PKG_STAGE' >&2; exit 2; }
	$< "$(PKG_NAME)" "$(PKG_VERSION)" "$(PKG_STAGE)" \
		$(ARCHIVES)/$(PKG_NAME)-$(PKG_VERSION).spkg "$(PKG_DESCRIPTION)"

.PHONY: pkg-check
pkg-check: tools
	python3 scripts/pkg-check.py
