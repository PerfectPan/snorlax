#!/bin/sh
# Builds a signed Release Snorlax.app with MARKETING_VERSION from packages/collector/package.json
# and a monotonically increasing CURRENT_PROJECT_VERSION from git history so macOS LaunchServices
# and smd recognize upgrades. With --install, replaces /Applications/Snorlax.app, refreshes
# LaunchServices, and relaunches it.
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
DEST="/Applications/Snorlax.app"
TEAM="${DEVELOPMENT_TEAM:-}"
INSTALL=0
AD_HOC=0

usage() {
  cat <<'EOF'
Usage: apps/macos/build-release.sh [options]

Options:
  --team <ID>     Apple Development Team ID (defaults to DEVELOPMENT_TEAM, Local.xcconfig, or existing signed app's TeamIdentifier)
  --ad-hoc        Build with ad-hoc signing (cannot use App Group / SMAppService; incompatible with --install)
  --install       Quit running Snorlax, install to /Applications/Snorlax.app (or --dest), and relaunch
  --dest <path>   Install destination for --install (default: /Applications/Snorlax.app)
  --regenerate    Regenerate Snorlax.xcodeproj before building (default; kept for compatibility)
  -h, --help      Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --team)
      [ $# -ge 2 ] && [ -n "$2" ] || { echo "error: --team requires a non-empty value" >&2; exit 2; }
      TEAM="$2"
      shift 2
      ;;
    --ad-hoc)
      AD_HOC=1
      shift
      ;;
    --install)
      INSTALL=1
      shift
      ;;
    --dest)
      [ $# -ge 2 ] && [ -n "$2" ] || { echo "error: --dest requires a non-empty value" >&2; exit 2; }
      DEST="$2"
      shift 2
      ;;
    --regenerate)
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

if [ "$AD_HOC" -eq 1 ] && [ "$INSTALL" -eq 1 ]; then
  echo "error: --install requires team signing so App Group and SMAppService keep working" >&2
  exit 2
fi

case "$DEST" in
  /*) ;;
  *) DEST="$PWD/$DEST" ;;
esac

detect_xcconfig_team() {
  settings=$(xcodebuild -project "$SCRIPT_DIR/Snorlax.xcodeproj" -target Snorlax -configuration Release -showBuildSettings) || return 1
  printf '%s\n' "$settings" \
    | sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM =[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p' \
    | head -n 1
}

detect_team() {
  for candidate in "$DEST" "$SCRIPT_DIR/DerivedData/Build/Products/Release/Snorlax.app"; do
    if [ -d "$candidate" ]; then
      found=$(codesign -dvv "$candidate" 2>&1 | sed -n 's/^TeamIdentifier=//p' | head -n 1 || true)
      if [ -n "$found" ] && [ "$found" != "not set" ]; then
        printf '%s\n' "$found"
        return 0
      fi
    fi
  done
  return 1
}

missing_team_error() {
  echo "error: no DEVELOPMENT_TEAM set and no signed Snorlax.app found to reuse TeamIdentifier from" >&2
  echo "Pass --team <TEAM_ID>, set DEVELOPMENT_TEAM=<TEAM_ID>, or write 'DEVELOPMENT_TEAM = <TEAM_ID>' to apps/macos/Local.xcconfig (or use --ad-hoc for a local unsigned build)." >&2
  exit 1
}

if [ "$AD_HOC" -eq 0 ] && [ -z "$TEAM" ] && [ ! -f "$SCRIPT_DIR/Local.xcconfig" ]; then
  TEAM=$(detect_team || true)
  [ -n "$TEAM" ] || missing_team_error
fi

MARKETING_VERSION=$(node -p "JSON.parse(require('node:fs').readFileSync(process.argv[1], 'utf8')).version" "$REPO_ROOT/packages/collector/package.json")
BUILD_VERSION=$(git -C "$REPO_ROOT" rev-list --count HEAD 2>/dev/null || echo 1)

cd "$SCRIPT_DIR"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen is required to generate Snorlax.xcodeproj" >&2
  exit 1
fi
xcodegen generate

if [ "$AD_HOC" -eq 0 ] && [ -z "$TEAM" ]; then
  if ! TEAM=$(detect_xcconfig_team); then
    echo "error: failed to read DEVELOPMENT_TEAM from apps/macos/Local.xcconfig via xcodebuild" >&2
    exit 1
  fi
  if [ -z "$TEAM" ]; then
    TEAM=$(detect_team || true)
    [ -n "$TEAM" ] || missing_team_error
  fi
fi

echo "Building Snorlax.app (version $MARKETING_VERSION, build $BUILD_VERSION)..."

if [ "$AD_HOC" -eq 1 ]; then
  xcodebuild -project Snorlax.xcodeproj -scheme Snorlax -configuration Release \
    -destination 'platform=macOS' \
    -derivedDataPath DerivedData \
    MARKETING_VERSION="$MARKETING_VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_VERSION" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY=- \
    CODE_SIGNING_REQUIRED=YES \
    CODE_SIGNING_ALLOWED=YES \
    DEVELOPMENT_TEAM= \
    build
else
  xcodebuild -project Snorlax.xcodeproj -scheme Snorlax -configuration Release \
    -destination 'platform=macOS' \
    -derivedDataPath DerivedData \
    MARKETING_VERSION="$MARKETING_VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_VERSION" \
    DEVELOPMENT_TEAM="$TEAM" \
    build
fi

BUILT_APP="$SCRIPT_DIR/DerivedData/Build/Products/Release/Snorlax.app"
codesign --verify --deep --strict "$BUILT_APP"

if [ "$INSTALL" -eq 1 ]; then
  echo "Installing $BUILT_APP -> $DEST..."
  pkill -x Snorlax 2>/dev/null || true
  sleep 1

  DEST_DIR=$(dirname "$DEST")
  STAGE="$DEST_DIR/.Snorlax.app.staging.$$"
  BACKUP="$DEST_DIR/.Snorlax.app.backup.$$"
  rm -rf "$STAGE" "$BACKUP"
  trap 'rm -rf "$STAGE"' EXIT
  ditto "$BUILT_APP" "$STAGE"
  codesign --verify --deep --strict "$STAGE"

  if [ -e "$DEST" ]; then
    mv "$DEST" "$BACKUP"
  fi
  if mv "$STAGE" "$DEST"; then
    rm -rf "$BACKUP"
  else
    [ -e "$BACKUP" ] && mv "$BACKUP" "$DEST"
    exit 1
  fi
  trap - EXIT

  LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [ -x "$LSREGISTER" ]; then
    "$LSREGISTER" -u "$BUILT_APP" >/dev/null 2>&1 || true
    "$LSREGISTER" -f -R -trusted "$DEST" >/dev/null 2>&1 || true
  fi

  open "$DEST"
  echo "Installed and launched $DEST (version $MARKETING_VERSION, build $BUILD_VERSION)."
else
  echo "Built $BUILT_APP (version $MARKETING_VERSION, build $BUILD_VERSION)."
fi
