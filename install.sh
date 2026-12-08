#!/usr/bin/env bash
# Build and install the sane-airscan WSD backend for the Homebrew sane-backends.
#
# What it does:
#   1. builds build/out/libsane-airscan.1.so (see build.sh)
#   2. copies it into the current sane-backends lib/sane directory
#   3. adds "airscan" to the global dll.conf
#   4. keeps a durable copy in ~/.local/share/sane-airscan
#   5. installs the scan-canon CLI + reinstall helper into ~/.local/bin
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

pkg-config --exists sane-backends || {
  echo "sane-backends not found. Install it first: brew install sane-backends" >&2
  exit 1
}

bash "$HERE/build.sh"
SO="$HERE/build/out/libsane-airscan.1.so"
[ -f "$SO" ] || { echo "build did not produce $SO" >&2; exit 1; }

LIBDIR="$(pkg-config --variable=libdir sane-backends)"
DEST="$LIBDIR/sane"
mkdir -p "$DEST"
cp "$SO" "$DEST/libsane-airscan.1.so"
ln -sf libsane-airscan.1.so "$DEST/libsane-airscan.so"

ETC="$(brew --prefix)/etc/sane.d"
mkdir -p "$ETC"
grep -qxF airscan "$ETC/dll.conf" 2>/dev/null || printf 'airscan\n' >> "$ETC/dll.conf"

# durable copy + per-user SANE config (used by scan-canon)
SHARE="$HOME/.local/share/sane-airscan"
mkdir -p "$SHARE/sane.d"
cp "$SO" "$SHARE/libsane-airscan.1.so"
printf 'airscan\n' > "$SHARE/sane.d/dll.conf"
if [ ! -f "$SHARE/sane.d/airscan.conf" ]; then
  cp "$HERE/examples/airscan.conf.example" "$SHARE/sane.d/airscan.conf"
fi

# CLI + reinstall helper
BINDIR="$HOME/.local/bin"
mkdir -p "$BINDIR"
install -m 755 "$HERE/scripts/scan-canon"            "$BINDIR/scan-canon"
install -m 755 "$HERE/scripts/reinstall-sane-airscan" "$BINDIR/reinstall-sane-airscan"

echo
echo "Backend installed to: $DEST"
echo "CLI installed to:     $BINDIR/scan-canon"
echo "Make sure $BINDIR is on your PATH, then run:  scan-canon --list"
