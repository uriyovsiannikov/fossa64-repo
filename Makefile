# Local paths belong in local.mk or on the command line.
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
