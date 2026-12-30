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
REGENERATE=0
AD_HOC=0

usage() {
  cat <<'EOF'
Usage: apps/macos/build-release.sh [options]

Options:
  --team <ID>     Apple Development Team ID (defaults to DEVELOPMENT_TEAM or existing signed app's TeamIdentifier)
  --ad-hoc        Build with ad-hoc signing (cannot use App Group / SMAppService; incompatible with --install)
  --install       Quit running Snorlax, install to /Applications/Snorlax.app (or --dest), and relaunch
  --dest <path>   Install destination for --install (default: /Applications/Snorlax.app)
  --regenerate    Force running xcodegen generate before building
  -h, --help      Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --team)
      [ $# -ge 2 ] || { echo "error: --team requires a value" >&2; exit 2; }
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
      [ $# -ge 2 ] || { echo "error: --dest requires a value" >&2; exit 2; }
      DEST="$2"
      shift 2
      ;;
    --regenerate)
      REGENERATE=1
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

if [ "$AD_HOC" -eq 0 ] && [ -z "$TEAM" ]; then
  TEAM=$(detect_team || true)
  if [ -z "$TEAM" ]; then
    echo "error: no DEVELOPMENT_TEAM set and no signed Snorlax.app found to reuse TeamIdentifier from" >&2
    echo "Pass --team <TEAM_ID> or set DEVELOPMENT_TEAM=<TEAM_ID> (or use --ad-hoc for a local unsigned build)." >&2
    exit 1
  fi
fi

MARKETING_VERSION=$(node -p "JSON.parse(require('node:fs').readFileSync(process.argv[1], 'utf8')).version" "$REPO_ROOT/packages/collector/package.json")
BUILD_VERSION=$(git -C "$REPO_ROOT" rev-list --count HEAD 2>/dev/null || echo 1)

cd "$SCRIPT_DIR"

needs_xcodegen() {
  [ "$REGENERATE" -eq 1 ] && return 0
  PBX="Snorlax.xcodeproj/project.pbxproj"
  [ ! -f "$PBX" ] && return 0
  [ "project.yml" -nt "$PBX" ] && return 0
  disk_swift=$(find Snorlax SnorlaxWidget Launcher SnorlaxKit/Tests/SnorlaxKitTests -name '*.swift' -type f 2>/dev/null | LC_ALL=C sort)
  pbx_swift=$(plutil -convert json -o - "$PBX" 2>/dev/null | node -e '
    const fs = require("node:fs");
    const path = require("node:path").posix;
    const doc = JSON.parse(fs.readFileSync(0, "utf8"));
    const objects = doc.objects ?? {};
    const mainGroup = objects[doc.rootObject]?.mainGroup;
    if (!mainGroup) process.exit(1);
    const out = [];
    const walk = (id, prefix) => {
      const obj = objects[id];
      if (!obj) return;
      if (obj.isa === "PBXGroup") {
        const base = obj.sourceTree === "SOURCE_ROOT" ? (obj.path ?? "") : obj.path ? (prefix ? path.join(prefix, obj.path) : obj.path) : prefix;
        for (const child of obj.children ?? []) walk(child, base);
      } else if (obj.isa === "PBXFileReference" && obj.path && (!obj.sourceTree || obj.sourceTree === "<group>" || obj.sourceTree === "SOURCE_ROOT")) {
        const full = path.normalize(obj.sourceTree === "SOURCE_ROOT" ? obj.path : prefix ? path.join(prefix, obj.path) : obj.path);
        if (full.endsWith(".swift")) out.push(full);
      }
    };
    walk(mainGroup, "");
    process.stdout.write(out.sort().join("\n"));
  ' 2>/dev/null) || return 0
  [ "$disk_swift" != "$pbx_swift" ] && return 0
  return 1
}

if needs_xcodegen; then
  if ! command -v xcodegen >/dev/null 2>&1; then
    echo "error: xcodegen is required to generate Snorlax.xcodeproj" >&2
    exit 1
  fi
  xcodegen generate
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
