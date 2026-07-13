#!/bin/sh
# Audit the undefined symbols of an example's Embedded Swift object against
# the allowlist that common/plugin/rockbox_shim.c + libgcc satisfy. Catching
# a new stdlib dependency here beats a cryptic GNU ld error deep in the
# Rockbox build.
#
# usage: check-undefined.sh <object-or-archive> [nm-tool]
set -e

OBJ="${1:?usage: check-undefined.sh <object> [nm]}"
NM="${2:-nm}"

# __aeabi_*      soft-float + EABI mem helpers (libgcc / rockbox_shim.c)
# __atomic_*     non-atomic stubs in rockbox_shim.c (single-threaded plugin)
# free/posix_memalign  bump allocator in rockbox_shim.c
# __stack_chk_*  rockbox_shim.c
# rb_splash, rb_hline, rb_set_foreground  Swift -> Rockbox calls
#            (rockbox_shim.c; see common/source/Rockbox.swift)
# sinf/cosf  rockbox_shim.c trig (see examples/cube)
ALLOW='^(__aeabi_|__atomic_|__stack_chk_|posix_memalign$|free$|rb_splash$|rb_hline$|rb_set_foreground$|sinf$|cosf$)'

BAD=$("$NM" -u "$OBJ" | awk '{print $NF}' | grep -Ev "$ALLOW" || true)

if [ -n "$BAD" ]; then
    echo "error: this example has undefined symbols outside the shim allowlist:" >&2
    echo "$BAD" | sed 's/^/    /' >&2
    echo "add an implementation to common/plugin/rockbox_shim.c (and this" >&2
    echo "allowlist) or avoid the Swift construct pulling it in." >&2
    exit 1
fi
echo "undefined-symbol audit: OK"
