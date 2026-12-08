#!/usr/bin/env bash
# Build libsane-airscan for macOS without avahi/mDNS.
#
# Produces build/out/libsane-airscan.1.so, a loadable SANE backend that can be
# dropped into the Homebrew sane-backends lib/sane directory (see install.sh).
#
# Tested on macOS 15 (Sequoia), Apple Silicon, Homebrew, sane-backends 1.4.0.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${WORK:-$HERE/build}"
OUT="$WORK/out"

SA_COMMIT="9da18d88c88f542671b24fc0433dd7d69dcb0132"
SA_URL="https://github.com/alexpevzner/sane-airscan.git"
AVAHI_URL="https://github.com/lathiat/avahi.git"
CONFDIR="${CONFDIR:-/opt/homebrew/etc/sane.d}"

command -v git        >/dev/null || { echo "git is required" >&2; exit 1; }
command -v clang      >/dev/null || { echo "clang (Xcode command line tools) is required" >&2; exit 1; }
command -v pkg-config >/dev/null || { echo "pkg-config is required" >&2; exit 1; }

for p in sane-backends libxml-2.0 gnutls libjpeg libpng libtiff-4; do
  pkg-config --exists "$p" || {
    echo "missing pkg-config package: $p" >&2
    echo "install dependencies: brew install sane-backends libxml2 gnutls jpeg-turbo libpng libtiff" >&2
    exit 1
  }
done

mkdir -p "$WORK"
SA="$WORK/sane-airscan"
AV="$WORK/avahi"

# --- sane-airscan at the pinned commit ---
if [ ! -d "$SA/.git" ]; then
  git clone "$SA_URL" "$SA"
fi
git -C "$SA" fetch --tags --quiet origin "$SA_COMMIT" 2>/dev/null || true
git -C "$SA" checkout --quiet "$SA_COMMIT"

# --- apply the macOS patch (idempotent) ---
PATCH="$HERE/patch/sane-airscan-macos.patch"
if git -C "$SA" apply --check "$PATCH" 2>/dev/null; then
  git -C "$SA" apply "$PATCH"
elif git -C "$SA" apply --reverse --check "$PATCH" 2>/dev/null; then
  echo "macOS patch already applied"
else
  echo "cannot apply $PATCH to the sane-airscan tree" >&2
  exit 1
fi

# --- avahi sources (only avahi-common is used) ---
if [ ! -d "$AV/.git" ]; then
  git clone --depth 1 "$AVAHI_URL" "$AV"
fi

# --- compile ---
SHIM="$HERE/compat"
OBJ="$OUT/obj"; INCD="$OUT/inc"
rm -rf "$OBJ" "$INCD"; mkdir -p "$OBJ" "$INCD"
: > "$INCD/config.h"

PKGS="libxml-2.0 gnutls libjpeg libpng libtiff-4"
read -r -a DEP_CFLAGS <<< "$(pkg-config --cflags $PKGS sane-backends)"
read -r -a DEP_LIBS   <<< "$(pkg-config --libs   $PKGS)"

COMMON=(
  -O2 -pthread -fPIC -W -Wall
  -D_DARWIN_C_SOURCE -D__APPLE_USE_RFC_3542
  -I"$SA" -I"$SHIM" -I"$AV" -I"$AV/avahi-common" -I"$INCD" -I/opt/homebrew/include
  -DCONFIG_SANE_CONFIG_DIR="\"$CONFDIR\""
  -include airscan-macos-compat.h
  "${DEP_CFLAGS[@]}"
)

cc_one() { local src="$1" obj="$2"; echo "CC $(basename "$src")"; clang -c "${COMMON[@]}" -o "$obj" "$src"; }

cd "$SA"
for f in airscan.c airscan-*.c sane_strstatus.c http_parser.c; do
  [ "$f" = "airscan-mdns.c" ] && continue
  cc_one "$f" "$OBJ/${f%.c}.o"
done
for f in simple-watch timeval malloc; do
  cc_one "$AV/avahi-common/$f.c" "$OBJ/avahi-$f.o"
done

clang -dynamiclib -o "$OUT/libsane-airscan.1.so" \
  "$OBJ"/*.o "${DEP_LIBS[@]}" -lm \
  -install_name @rpath/libsane-airscan.1.so

echo
echo "Built: $OUT/libsane-airscan.1.so"
file "$OUT/libsane-airscan.1.so"
