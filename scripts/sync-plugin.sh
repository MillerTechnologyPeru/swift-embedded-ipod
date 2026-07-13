#!/bin/sh
# Copy an example's plugin sources + the shared common/plugin/ runtime shim
# + its prebuilt lib<example>.a into the Rockbox tree, and (idempotently)
# register the plugin in SUBDIRS.
#
# usage: sync-plugin.sh <example-name> [rockbox-dir]
set -e

EXAMPLE="${1:?usage: sync-plugin.sh <example-name> [rockbox-dir]}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROCKBOX="${2:-$HERE/rockbox}"
EXDIR="$HERE/examples/$EXAMPLE"
PLUGDIR="$ROCKBOX/apps/plugins/$EXAMPLE"

[ -d "$ROCKBOX/apps/plugins" ] || {
    echo "error: no Rockbox tree at $ROCKBOX (run get-rockbox.sh first)" >&2
    exit 1
}
[ -d "$EXDIR/plugin" ] || {
    echo "error: no examples/$EXAMPLE/plugin (unknown example?)" >&2
    exit 1
}

mkdir -p "$PLUGDIR"
cp "$HERE"/common/plugin/rockbox_shim.c \
   "$HERE"/common/plugin/rockbox_shim.h \
   "$PLUGDIR/"
cp "$EXDIR"/plugin/*.c \
   "$EXDIR"/plugin/SOURCES \
   "$EXDIR"/plugin/"$EXAMPLE".make \
   "$PLUGDIR/"

if [ -f "$HERE/build/$EXAMPLE/lib$EXAMPLE.a" ]; then
    cp "$HERE/build/$EXAMPLE/lib$EXAMPLE.a" "$PLUGDIR/"
else
    echo "error: build/$EXAMPLE/lib$EXAMPLE.a not present yet (run make swift first)" >&2
    exit 1
fi

if ! grep -q "^$EXAMPLE\$" "$ROCKBOX/apps/plugins/SUBDIRS"; then
    cat >> "$ROCKBOX/apps/plugins/SUBDIRS" <<EOF

/* Embedded Swift $EXAMPLE example (see apps/plugins/$EXAMPLE) */
$EXAMPLE
EOF
    echo "registered $EXAMPLE in SUBDIRS"
fi

echo "plugin synced into $PLUGDIR"
