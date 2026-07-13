HELLOSRCDIR := $(APPSDIR)/plugins/hello
HELLOBUILDDIR := $(BUILDDIR)/apps/plugins/hello

ROCKS += $(HELLOBUILDDIR)/hello.rock

HELLO_SRC := $(call preprocess, $(HELLOSRCDIR)/SOURCES)
HELLO_OBJ := $(call c2obj, $(HELLO_SRC))
OTHER_SRC += $(HELLO_SRC)

# Any .a listed as a prerequisite of the .rock target gets linked in by
# the generic rule in plugins.make (same mechanic apps/plugins/mikmod and
# apps/plugins/pdbox use for their own prebuilt libraries) -- this is how
# the prebuilt Embedded Swift archive reaches the plugin.
$(HELLOBUILDDIR)/hello.rock: $(HELLO_OBJ) $(HELLOSRCDIR)/libhello.a
