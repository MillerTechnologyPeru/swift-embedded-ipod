CUBESRCDIR := $(APPSDIR)/plugins/cube
CUBEBUILDDIR := $(BUILDDIR)/apps/plugins/cube

ROCKS += $(CUBEBUILDDIR)/cube.rock

CUBE_SRC := $(call preprocess, $(CUBESRCDIR)/SOURCES)
CUBE_OBJ := $(call c2obj, $(CUBE_SRC))
OTHER_SRC += $(CUBE_SRC)

# Any .a listed as a prerequisite of the .rock target gets linked in by
# the generic rule in plugins.make (same mechanic apps/plugins/mikmod and
# apps/plugins/pdbox use for their own prebuilt libraries) -- this is how
# the prebuilt Embedded Swift archive reaches the plugin.
$(CUBEBUILDDIR)/cube.rock: $(CUBE_OBJ) $(CUBESRCDIR)/libcube.a
