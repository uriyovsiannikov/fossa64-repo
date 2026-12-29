# A port can be built directly with make -C ports/<name>.
ROOT := $(abspath ../..)
-include $(ROOT)/local.mk
FOSSA64_SRC ?= ../fossa64
override export FOSSA64_REPO := $(ROOT)
override export FOSSA64_SRC := $(abspath $(if $(filter /%,$(FOSSA64_SRC)),$(FOSSA64_SRC),$(ROOT)/$(FOSSA64_SRC)))
.DEFAULT_GOAL := all
ifneq ($(PACKAGE),)
.PHONY: all
all:
	+$(MAKE) -C "$(ROOT)" repo/_pkges/$(PACKAGE)
endif
