#ifndef ROCKBOX_SHIM_H
#define ROCKBOX_SHIM_H

/* The C surface Swift calls into (see source/Rockbox.swift). Exposed to
 * swiftc's Clang importer as the `CRockbox` module (module.modulemap);
 * implemented in rockbox_shim.c, which links `rb` (Rockbox's plugin API
 * table) directly since it's a C plugin translation unit like any other.
 *
 * Fixed-arity by design: Embedded Swift can't call variadic C functions
 * like rb->splash directly.
 */
void rb_splash(const char *text, int seconds);

#endif
