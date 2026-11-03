#!/usr/bin/env bash
# Host-side engine corpus — no device, no simulator. Run this before any build.
set -euo pipefail
cd "$(dirname "$0")/.."
TC=/home/_1/.local/share/swiftly/toolchains/6.4.2/usr
export PATH="$TC/bin:$PATH"
export LD_LIBRARY_PATH="$TC/lib:/home/_1/.local/lib:/usr/lib"
export TMPDIR=/home/_1/tmp/xtool-build
mkdir -p "$TMPDIR"
swift run --scratch-path .build-host EngineCheck
