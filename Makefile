# local paths belong in local.mk or on the command line
.DEFAULT_GOAL := help
-include local.mk
FOSSA64_SRC ?= ../fossa64
OS := $(abspath $(FOSSA64_SRC))
override export FOSSA64_SRC := $(OS)
override export FOSSA64_REPO := $(CURDIR)
BUILD_DIR := build
ARCHIVES := repo/_pkges
HOST_CC ?= cc
CC := gcc
export HOST_CC CC
PORTS := $(sort $(notdir $(patsubst %/,%,$(dir $(wildcard ports/*/Makefile)))))
# public port names start independent make processes that share the SDK
# and host binaries. schedule those entry points in order. the inner builds
# still use the jobserver for parallel compilation
ifneq ($(filter $(PORTS),$(MAKECMDGOALS)),)
.NOTPARALLEL:
endif

.PHONY: help list tools pkg-new pkg-publish pkg-from-stage $(PORTS)
help:
	@echo 'make list | make <port> | make tools | make pkg-new NAME=... VERSION=...'
	@echo 'Set FOSSA64_SRC in local.mk or on the command line to locate the OS sources.'
list:
	@printf '%s\n' $(PORTS)
$(PORTS):
	+$(MAKE) -C ports/$@

pkg-new:
	python3 scripts/pkg-new.py "$(NAME)" "$(VERSION)" "$(DESCRIPTION)"
pkg-publish:
	PKGS="$(PKGS)" python3 scripts/pkg-publish.py

include mk/host.mk
include mk/sdk.mk
include mk/ports.mk
include ports/xfce/port.mk
include mk/desktop.mk
