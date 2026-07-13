#!/bin/sh
# Audit the undefined symbols of the Embedded Swift object against the
# allowlist that rockbox_shim.c + libgcc satisfy. Catching a new stdlib
# dependency here beats a cryptic GNU ld error deep in the Rockbox build.
#
# usage: check-undefined.sh <object-or-archive> [nm-tool]
set -e

OBJ="${1:?usage: check-undefined.sh <object> [nm]}"
NM="${2:-nm}"

# __aeabi_*      soft-float + EABI mem helpers (libgcc / rockbox_shim.c)
# __atomic_*     non-atomic stubs in rockbox_shim.c (single-threaded plugin)
# free/posix_memalign  bump allocator in rockbox_shim.c
# __stack_chk_*  rockbox_shim.c
# rb_splash      Swift -> Rockbox call (rockbox_shim.c; see source/Rockbox.swift)
ALLOW='^(__aeabi_|__atomic_|__stack_chk_|posix_memalign$|free$|rb_splash$)'

BAD=$("$NM" -u "$OBJ" | awk '{print $NF}' | grep -Ev "$ALLOW" || true)

if [ -n "$BAD" ]; then
    echo "error: libhello has undefined symbols outside the shim allowlist:" >&2
    echo "$BAD" | sed 's/^/    /' >&2
    echo "add an implementation to rockbox_shim.c (and this allowlist) or" >&2
    echo "avoid the Swift construct pulling it in." >&2
    exit 1
fi
echo "undefined-symbol audit: OK"
