#---------------------------------------------------------------------------------
#
# Shared build logic for every example. An example's own Makefile sets
# EXAMPLE, MODULE_NAME, CATEGORY, and EXAMPLE_SWIFT_SRC, then does
# `include ../../mk/common.mk`. See examples/hello/Makefile for the
# minimal case.
#
# Two-stage build, same as every example:
#   1. `make swift` -- host swiftc compiles common/source/Rockbox.swift +
#      the example's own Swift into one Embedded Swift object for
#      armv4t-none-none-eabi (the Nano 2G's FPU-less ARM940T), audits its
#      undefined symbols, and archives lib<example>.a.
#   2. `make rock`  -- syncs common/plugin/ + the example's plugin/ +
#      lib<example>.a into a pinned Rockbox tree (shared across all
#      examples -- one checkout, one toolchain) and runs Rockbox's own
#      build to produce <example>.rock.
#
#   make install IPOD=/Volumes/<name>  -- copy <example>.rock onto a mounted iPod.
#
#---------------------------------------------------------------------------------

ROOT            := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
ROCKBOX_SHA     := 078a506dfd0deb18165a3ed80c7fcbdb3afb0d31
SWIFT_TOOLCHAIN ?= $(HOME)/Library/Developer/Toolchains/swift-6.3.2-RELEASE.xctoolchain
SWIFTC          ?= $(SWIFT_TOOLCHAIN)/usr/bin/swiftc
NM              ?= nm
# BSD ar mangles ELF members; the Swift toolchain's llvm-ar (next to swiftc)
# emits GNU format. (:= because make predefines AR=ar, which ?= defers to.)
AR              := $(dir $(SWIFTC))llvm-ar
DOCKER          ?= docker
DOCKER_IMAGE    := debian:bookworm
DOCKER_VOLUME   := rbdev
DOCKER_APT      := build-essential texinfo flex bison wget curl xz-utils bzip2 \
                   patch file ca-certificates zip automake autoconf libtool \
                   libtool-bin perl python3
RBDEV_PREFIX    ?= $(HOME)/rbdev

ROCKBOX_DIR := $(ROOT)/rockbox
BUILD       := $(ROOT)/build/$(EXAMPLE)
COMMON      := $(ROOT)/common

SWIFTFLAGS := -target armv4t-none-none-eabi \
              -enable-experimental-feature Embedded \
              -wmo -Osize \
              -module-name $(MODULE_NAME) \
              -Xcc -ffreestanding \
              -Xcc -fmodule-map-file=$(COMMON)/plugin/module.modulemap

SWIFT_SRC := $(COMMON)/source/Rockbox.swift $(EXAMPLE_SWIFT_SRC)

.PHONY: all swift toolchain rockbox-tree sync rock install clean

all: swift

$(BUILD):
	@mkdir -p $@

#---------------------------------------------------------------------------------
# Stage 1: Swift -> armv4t object -> audited static archive.
#---------------------------------------------------------------------------------
$(BUILD)/$(EXAMPLE).swift.o: $(SWIFT_SRC) $(COMMON)/plugin/module.modulemap $(COMMON)/plugin/rockbox_shim.h | $(BUILD)
	@echo compiling Swift \(armv4t\) for $(EXAMPLE)
	$(SWIFTC) $(SWIFTFLAGS) -c $(SWIFT_SRC) -o $@

$(BUILD)/lib$(EXAMPLE).a: $(BUILD)/$(EXAMPLE).swift.o $(ROOT)/scripts/check-undefined.sh
	sh $(ROOT)/scripts/check-undefined.sh $< $(NM)
	rm -f $@
	$(AR) crs $@ $<

swift: $(BUILD)/lib$(EXAMPLE).a

#---------------------------------------------------------------------------------
# Stage 2: Rockbox. The toolchain is built once into the named Docker volume
# (or natively if already on Linux) and shared by every example; the .rock
# build reuses it, mounting the pinned Rockbox checkout (also shared).
#---------------------------------------------------------------------------------
rockbox-tree:
	sh $(ROOT)/scripts/get-rockbox.sh $(ROCKBOX_SHA) $(ROCKBOX_DIR)

toolchain: rockbox-tree
ifeq ($(shell uname -s),Linux)
	@# Native Linux host: build directly, no Docker needed (matches CI).
	mkdir -p $(RBDEV_PREFIX)/dl
	export MAKEFLAGS=-j$$(nproc); \
	yes "" | $(ROCKBOX_DIR)/tools/rockboxdev.sh --target=a --prefix=$(RBDEV_PREFIX) \
	    --dlwhere=$(RBDEV_PREFIX)/dl --builddir=/tmp/rbbuild
else
	$(DOCKER) volume create $(DOCKER_VOLUME)
	$(DOCKER) run --rm -v $(DOCKER_VOLUME):/opt/rbdev \
	    -v $(ROCKBOX_DIR):/rockbox:ro $(DOCKER_IMAGE) bash -c '\
	    set -e; apt-get update -qq; \
	    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $(DOCKER_APT) >/dev/null; \
	    export MAKEFLAGS=-j$$(nproc); \
	    mkdir -p /opt/rbdev/dl; \
	    yes "" | /rockbox/tools/rockboxdev.sh --target=a --prefix=/opt/rbdev \
	        --dlwhere=/opt/rbdev/dl --builddir=/tmp/rbbuild'
endif

sync: rockbox-tree swift
	sh $(ROOT)/scripts/sync-plugin.sh $(EXAMPLE) $(ROCKBOX_DIR)

ifeq ($(shell uname -s),Linux)
rock: sync
	sh $(ROOT)/scripts/clean-host-tools.sh $(ROCKBOX_DIR)
	export PATH=$(RBDEV_PREFIX)/bin:$$PATH; \
	mkdir -p $(ROCKBOX_DIR)/build-nano2g; cd $(ROCKBOX_DIR)/build-nano2g; \
	[ -f Makefile ] || ../tools/configure --target=ipodnano2g --type=n; \
	make -j$$(nproc) rocks; \
	arm-elf-eabi-size apps/plugins/$(EXAMPLE)/$(EXAMPLE).elf 2>/dev/null || true
	cp $(ROCKBOX_DIR)/build-nano2g/apps/plugins/$(EXAMPLE)/$(EXAMPLE).rock $(BUILD)/
	@echo "built $(BUILD)/$(EXAMPLE).rock"
else
rock: sync
	sh $(ROOT)/scripts/clean-host-tools.sh $(ROCKBOX_DIR)
	$(DOCKER) run --rm -v $(DOCKER_VOLUME):/opt/rbdev \
	    -v $(ROCKBOX_DIR):/rockbox $(DOCKER_IMAGE) bash -c '\
	    set -e; apt-get update -qq; \
	    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
	        build-essential perl zip unzip wget ca-certificates python3 >/dev/null; \
	    export PATH=/opt/rbdev/bin:$$PATH; \
	    mkdir -p /rockbox/build-nano2g; cd /rockbox/build-nano2g; \
	    [ -f Makefile ] || ../tools/configure --target=ipodnano2g --type=n; \
	    make -j$$(nproc) rocks; \
	    arm-elf-eabi-size apps/plugins/$(EXAMPLE)/$(EXAMPLE).elf 2>/dev/null || true'
	cp $(ROCKBOX_DIR)/build-nano2g/apps/plugins/$(EXAMPLE)/$(EXAMPLE).rock $(BUILD)/
	@echo "built $(BUILD)/$(EXAMPLE).rock"
endif

install: $(BUILD)/$(EXAMPLE).rock
	@test -n "$(IPOD)" || { echo "usage: make install IPOD=/Volumes/<ipod>"; exit 1; }
	mkdir -p "$(IPOD)/.rockbox/rocks/$(CATEGORY)"
	cp $(BUILD)/$(EXAMPLE).rock "$(IPOD)/.rockbox/rocks/$(CATEGORY)/"
	@echo "installed to $(IPOD)/.rockbox/rocks/$(CATEGORY)/$(EXAMPLE).rock"

clean:
	rm -rf $(BUILD)
