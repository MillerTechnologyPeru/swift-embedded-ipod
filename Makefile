#---------------------------------------------------------------------------------
#
# Embedded Swift "hello world" -- Rockbox plugin for the iPod Nano 2G.
#
# Two-stage build:
#   1. `make swift` -- host swiftc compiles source/Hello.swift into one
#      Embedded Swift object for armv4t-none-none-eabi (the Nano 2G's
#      FPU-less ARM940T), audits its undefined symbols against what
#      plugin/rockbox_shim.c provides, and archives libhello.a.
#   2. `make rock`  -- syncs plugin/ + libhello.a into a pinned Rockbox tree
#      and runs Rockbox's own build (configure --target=ipodnano2g) to
#      produce hello.rock. The arm-elf-eabi-gcc cross toolchain lives in a
#      Docker volume (`make toolchain` builds it once, ~40min) because
#      GCC 9.5 can't be built with an arm64 macOS host natively; on a
#      native Linux host it builds directly, no Docker needed.
#
#   make install IPOD=/Volumes/<name>  -- copy hello.rock onto a mounted iPod.
#
# No simulator target: this is intentionally device-only. A UI-simulator
# build needs a host-architecture stand-in for the Swift object (see
# celeste-swift's ports/iPod, which uses a C stub, for that pattern).
#
#---------------------------------------------------------------------------------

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

BUILD := build

SWIFTFLAGS := -target armv4t-none-none-eabi \
              -enable-experimental-feature Embedded \
              -wmo -Osize \
              -module-name Hello \
              -Xcc -ffreestanding \
              -Xcc -fmodule-map-file=plugin/module.modulemap

SWIFT_SRC := source/Hello.swift source/Rockbox.swift

.PHONY: all swift toolchain rockbox-tree sync rock install clean distclean

all: swift

$(BUILD):
	@mkdir -p $@

#---------------------------------------------------------------------------------
# Stage 1: Swift -> armv4t object -> audited static archive.
#---------------------------------------------------------------------------------
$(BUILD)/hello.swift.o: $(SWIFT_SRC) plugin/module.modulemap plugin/rockbox_shim.h | $(BUILD)
	@echo compiling Swift \(armv4t\)
	$(SWIFTC) $(SWIFTFLAGS) -c $(SWIFT_SRC) -o $@

$(BUILD)/libhello.a: $(BUILD)/hello.swift.o scripts/check-undefined.sh
	sh scripts/check-undefined.sh $< $(NM)
	rm -f $@
	$(AR) crs $@ $<

swift: $(BUILD)/libhello.a

#---------------------------------------------------------------------------------
# Stage 2: Rockbox. The toolchain is built once into the named Docker volume
# (or natively if already on Linux); the .rock build reuses it, mounting
# this repo's pinned Rockbox checkout.
#---------------------------------------------------------------------------------
rockbox-tree:
	sh scripts/get-rockbox.sh $(ROCKBOX_SHA)

toolchain: rockbox-tree
ifeq ($(shell uname -s),Linux)
	@# Native Linux host: build directly, no Docker needed (matches CI).
	mkdir -p $(RBDEV_PREFIX)/dl
	export MAKEFLAGS=-j$$(nproc); \
	yes "" | rockbox/tools/rockboxdev.sh --target=a --prefix=$(RBDEV_PREFIX) \
	    --dlwhere=$(RBDEV_PREFIX)/dl --builddir=/tmp/rbbuild
else
	$(DOCKER) volume create $(DOCKER_VOLUME)
	$(DOCKER) run --rm -v $(DOCKER_VOLUME):/opt/rbdev \
	    -v $(abspath rockbox):/rockbox:ro $(DOCKER_IMAGE) bash -c '\
	    set -e; apt-get update -qq; \
	    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $(DOCKER_APT) >/dev/null; \
	    export MAKEFLAGS=-j$$(nproc); \
	    mkdir -p /opt/rbdev/dl; \
	    yes "" | /rockbox/tools/rockboxdev.sh --target=a --prefix=/opt/rbdev \
	        --dlwhere=/opt/rbdev/dl --builddir=/tmp/rbbuild'
endif

sync: rockbox-tree swift
	sh scripts/sync-plugin.sh $(abspath rockbox)

ifeq ($(shell uname -s),Linux)
rock: sync
	export PATH=$(RBDEV_PREFIX)/bin:$$PATH; \
	mkdir -p rockbox/build-nano2g; cd rockbox/build-nano2g; \
	[ -f Makefile ] || ../tools/configure --target=ipodnano2g --type=n; \
	make -j$$(nproc) rocks; \
	arm-elf-eabi-size apps/plugins/hello.elf 2>/dev/null || true
	cp rockbox/build-nano2g/apps/plugins/hello/hello.rock $(BUILD)/
	@echo "built $(BUILD)/hello.rock"
else
rock: sync
	$(DOCKER) run --rm -v $(DOCKER_VOLUME):/opt/rbdev \
	    -v $(abspath rockbox):/rockbox $(DOCKER_IMAGE) bash -c '\
	    set -e; apt-get update -qq; \
	    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
	        build-essential perl zip unzip wget ca-certificates python3 >/dev/null; \
	    export PATH=/opt/rbdev/bin:$$PATH; \
	    mkdir -p /rockbox/build-nano2g; cd /rockbox/build-nano2g; \
	    [ -f Makefile ] || ../tools/configure --target=ipodnano2g --type=n; \
	    make -j$$(nproc) rocks; \
	    arm-elf-eabi-size apps/plugins/hello.elf 2>/dev/null || true'
	cp rockbox/build-nano2g/apps/plugins/hello/hello.rock $(BUILD)/
	@echo "built $(BUILD)/hello.rock"
endif

install: $(BUILD)/hello.rock
	@test -n "$(IPOD)" || { echo "usage: make install IPOD=/Volumes/<ipod>"; exit 1; }
	mkdir -p "$(IPOD)/.rockbox/rocks/apps"
	cp $(BUILD)/hello.rock "$(IPOD)/.rockbox/rocks/apps/"
	@echo "installed to $(IPOD)/.rockbox/rocks/apps/hello.rock"

clean:
	rm -rf $(BUILD)

distclean: clean
	rm -rf rockbox
