#!/bin/sh
# Copy the hello plugin sources + prebuilt libhello.a into the Rockbox tree
# and (idempotently) register the plugin in SUBDIRS.
set -e

HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROCKBOX="${1:-$HERE/rockbox}"
PLUGDIR="$ROCKBOX/apps/plugins/hello"

[ -d "$ROCKBOX/apps/plugins" ] || {
    echo "error: no Rockbox tree at $ROCKBOX (run get-rockbox.sh first)" >&2
    exit 1
}

mkdir -p "$PLUGDIR"
cp "$HERE"/plugin/hello.c \
   "$HERE"/plugin/rockbox_shim.c \
   "$HERE"/plugin/rockbox_shim.h \
   "$HERE"/plugin/SOURCES \
   "$HERE"/plugin/hello.make \
   "$PLUGDIR/"

if [ -f "$HERE/build/libhello.a" ]; then
    cp "$HERE/build/libhello.a" "$PLUGDIR/"
else
    echo "error: build/libhello.a not present yet (run make swift first)" >&2
    exit 1
fi

if ! grep -q '^hello$' "$ROCKBOX/apps/plugins/SUBDIRS"; then
    cat >> "$ROCKBOX/apps/plugins/SUBDIRS" <<'EOF'

/* Embedded Swift hello world (see apps/plugins/hello) */
hello
EOF
    echo "registered hello in SUBDIRS"
fi

echo "plugin synced into $PLUGDIR"
