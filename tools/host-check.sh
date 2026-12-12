#!/usr/bin/env bash
# Host-side corpora — no device, no simulator. Run this before any build.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$(uname)" = "Linux" ]; then
  TC=/home/_1/.local/share/swiftly/toolchains/6.4.2/usr
  export PATH="$TC/bin:$PATH"
  export LD_LIBRARY_PATH="$TC/lib:/home/_1/.local/lib:/usr/lib"
  export TMPDIR=/home/_1/tmp/xtool-build
  mkdir -p "$TMPDIR"
fi

swift run --scratch-path .build-host EngineCheck

# The desk runner writes a whole Documents tree, so it gets a scratch one that is
# thrown away afterwards. REDINK_DESK_ROOT is unset means it refuses to start.
DESK_ROOT=$(mktemp -d /tmp/redink-desk-XXXXXX)
export REDINK_DESK_ROOT="$DESK_ROOT"
status=0
swift run --scratch-path .build-host DeskCheck || status=$?
rm -rf "$DESK_ROOT"

# The importer's grammar. The synthetic fixture always runs; the real Cambridge
# files do not live in this tree (they are the exam board's copyright), so the
# second half only grades when somebody has pulled them down:
#
#   pdftotext -bbox 9700_s24_ms_41.pdf ms.xml && python3 tools/words-from-pdf.py ms.xml > ms.words.tsv
#
export REDINK_IMPORT_MS="${REDINK_IMPORT_MS:-/home/_1/tmp/cie/ms.words.tsv}"
export REDINK_IMPORT_QP="${REDINK_IMPORT_QP:-/home/_1/tmp/cie/qp.words.tsv}"
swift run --scratch-path .build-host ImportCheck || status=$?
exit $status
