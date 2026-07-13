#!/bin/sh
# rockbox/tools/{bmp2rb,convbdf,...} are tiny host-native helper binaries.
# If this checkout is ever built from more than one host (e.g. natively on
# Linux CI, then again via Docker on macOS), whichever build ran last
# leaves these in a format the other host can't execute -- the Rockbox
# build then fails with a cryptic shell "Syntax error" trying to
# interpret the wrong-format binary as a script. Remove them before each
# build; they're cheap to remake.
set -e

ROCKBOX="${1:?usage: clean-host-tools.sh <rockbox-dir>}"
TOOLS="$ROCKBOX/tools"

[ -d "$TOOLS" ] || exit 0
cd "$TOOLS"
rm -f bmp2rb codepages convbdf mkboot rdf2binary scramble uclpack
