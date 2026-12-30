#!/bin/sh
# Renders worst-case synthetic macOS UI views at @2x, checks pixel-rail geometry
# invariants, or captures live running Snorlax windows silently via CGWindowID.
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
FIXTURE="$REPO_ROOT/packages/protocol/fixtures/snapshot.json"
OUT_DIR=""
LIVE=0

usage() {
  cat <<'EOF'
Usage: apps/macos/verify-ui.sh [options]

Options:
  --out <dir>   Keep rendered/captured PNGs in <dir> (required for --live)
  --live        Capture running Snorlax windows via CGWindowID + screencapture
  -h, --help    Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --out)
      [ $# -ge 2 ] && [ -n "$2" ] || { echo "error: --out requires a non-empty value" >&2; exit 2; }
      OUT_DIR="$2"
      shift 2
      ;;
    --live)
      LIVE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ "$LIVE" -eq 1 ] && [ -z "$OUT_DIR" ]; then
  echo "error: --live requires --out <dir> so you can inspect and delete local captures" >&2
  exit 2
fi

WORK=$(mktemp -d)
cleanup() { rm -rf "$WORK"; }
trap cleanup EXIT
trap 'cleanup; trap - INT; kill -INT $$' INT
trap 'cleanup; trap - TERM; kill -TERM $$' TERM
trap 'cleanup; trap - HUP; kill -HUP $$' HUP
HOME_DIR="$WORK/home"
mkdir -p "$HOME_DIR"
ARCH=$(uname -m)

if [ -n "$OUT_DIR" ]; then
  TARGET_OUT="$OUT_DIR"
else
  TARGET_OUT="$WORK/out"
fi

# Compile SnorlaxKit and the app views directly so verification needs no Apple ID
# and never touches ~/Library/Application Support/snorlax or the App Group container.
swiftc -emit-module -emit-library -static -module-name SnorlaxKit -target "${ARCH}-apple-macos14.0" \
  "$SCRIPT_DIR"/SnorlaxKit/Sources/SnorlaxKit/*.swift \
  "$SCRIPT_DIR"/SnorlaxKit/Sources/SnorlaxKit/Generated/*.swift \
  -emit-module-path "$WORK/SnorlaxKit.swiftmodule" \
  -o "$WORK/libSnorlaxKit.a"

set --
for f in "$SCRIPT_DIR"/Snorlax/*.swift "$SCRIPT_DIR"/Snorlax/Theme/*.swift; do
  case "$f" in
    */SnorlaxApp.swift) continue ;;
    *) set -- "$@" "$f" ;;
  esac
done

swiftc -parse-as-library -target "${ARCH}-apple-macos14.0" \
  -I "$WORK" -L "$WORK" -lSnorlaxKit \
  "$@" \
  "$SCRIPT_DIR/verify-ui.swift" \
  -o "$WORK/verify-ui"

if [ "$LIVE" -eq 1 ]; then
  SNORLAX_HOME="$HOME_DIR" "$WORK/verify-ui" --live "$TARGET_OUT"
else
  SNORLAX_HOME="$HOME_DIR" "$WORK/verify-ui" "$FIXTURE" "$TARGET_OUT"
fi
