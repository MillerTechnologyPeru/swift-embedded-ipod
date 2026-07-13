#---------------------------------------------------------------------------------
#
# Embedded Swift examples for the iPod Nano 2G, running as Rockbox plugins.
#
# Each example under examples/<name>/ has its own thin Makefile (see
# examples/hello/Makefile) that sets a few variables and includes
# mk/common.mk, which does the actual building. This top-level Makefile is
# just a convenience wrapper so you don't have to `cd examples/<name>`:
#
#   make list                    -- show available examples
#   make EXAMPLE=hello rock      -- build examples/hello/build/hello.rock
#   make EXAMPLE=hello install IPOD=/Volumes/<name>
#
# (equivalent to `make -C examples/hello rock`, etc.)
#
#---------------------------------------------------------------------------------

EXAMPLES := $(notdir $(wildcard examples/*))
EXAMPLE  ?= hello

.PHONY: list swift toolchain rockbox-tree sync rock install clean distclean

list:
	@echo "Examples: $(EXAMPLES)"
	@echo "Usage: make EXAMPLE=<name> <target>  (default target: swift; EXAMPLE defaults to hello)"

swift toolchain rockbox-tree sync rock install clean:
	$(MAKE) -C examples/$(EXAMPLE) $@

distclean:
	rm -rf rockbox build
