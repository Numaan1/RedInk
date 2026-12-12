#!/usr/bin/env bash
# Unsigned device build for LiveContainer. Never add --sign: that path demands
# revoking live Apple certificates.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$(uname)" = "Linux" ]; then
  TC=/home/_1/.local/share/swiftly/toolchains/6.4.2/usr
  export PATH="$TC/bin:$HOME/.local/bin:$PATH"
  export LD_LIBRARY_PATH="$TC/lib:/home/_1/.local/lib:/usr/lib"
  export LD_PRELOAD=/usr/lib/libncursesw.so.6
  export TMPDIR=/home/_1/tmp/xtool-build
  mkdir -p "$TMPDIR"
fi

exec xtool dev build -c release --ipa
