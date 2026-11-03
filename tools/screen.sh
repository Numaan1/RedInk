#!/usr/bin/env bash
# Grab one frame of the iPhone's own screen, so the app can be judged on the
# device rather than on a mock. No root: pymobiledevice3 opens the iOS 17+
# tunnel in-process, and uvx keeps it out of the system packages.
#
# This path only *looks* at the phone. Installing through it would need a signed
# build, and we deliberately never sign, so RedInk goes on via LiveContainer.
set -euo pipefail

OUT=${1:-/home/_1/tmp/redink-screen.png}
PMD3=(uvx --from pymobiledevice3 pymobiledevice3)

if ! "${PMD3[@]}" usbmux list 2>/dev/null | grep -qi '"ProductId"'; then
  echo "No iPhone on USB: plug it in, unlock it, and tap Trust." >&2
  exit 2
fi

rm -f "$OUT"
"${PMD3[@]}" developer dvt screenshot "$OUT" --userspace 2>&1 | tail -3 || true

if [ ! -s "$OUT" ]; then
  echo "Screenshot failed. The usual cause on iOS 17+ is a missing developer disk" >&2
  echo "image; check with: ${PMD3[*]} mounter list --userspace" >&2
  exit 1
fi
echo "$OUT"
