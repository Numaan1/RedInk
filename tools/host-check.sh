#!/usr/bin/env bash
# Host-side corpora — no device, no simulator. Run this before any build.
set -euo pipefail
cd "$(dirname "$0")/.."
TC=/home/_1/.local/share/swiftly/toolchains/6.4.2/usr
export PATH="$TC/bin:$PATH"
export LD_LIBRARY_PATH="$TC/lib:/home/_1/.local/lib:/usr/lib"
export TMPDIR=/home/_1/tmp/xtool-build
mkdir -p "$TMPDIR"

swift run --scratch-path .build-host EngineCheck

# The desk runner writes a whole Documents tree, so it gets a scratch one that is
# thrown away afterwards. REDINK_DESK_ROOT is unset means it refuses to start.
DESK_ROOT=$(mktemp -d /tmp/redink-desk-XXXXXX)
export REDINK_DESK_ROOT="$DESK_ROOT"
status=0
swift run --scratch-path .build-host DeskCheck || status=$?
rm -rf "$DESK_ROOT"
exit $status
