#ifndef ROCKBOX_SHIM_H
#define ROCKBOX_SHIM_H

/* The C surface Swift calls into (see common/source/Rockbox.swift). Exposed
 * to swiftc's Clang importer as the `CRockbox` module (module.modulemap);
 * implemented in rockbox_shim.c, which links `rb` (Rockbox's plugin API
 * table) directly since it's a C plugin translation unit like any other.
 *
 * Fixed-arity by design: Embedded Swift can't call variadic C functions
 * like rb->splash directly.
 */
void rb_splash(const char *text, int seconds);

/* No libm on this freestanding target; ARM940T has no FPU either, so
 * these are pure soft-float C, not hardware trig. Declared here (rather
 * than kept file-static in rockbox_shim.c) because examples/cube's Swift
 * calls them directly -- there's no reason to route plain math through a
 * `Rockbox.*` wrapper meant for actual Rockbox calls. */
float sinf(float x);
float cosf(float x);

#endif
