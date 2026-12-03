#!/usr/bin/env bash
set -euo pipefail

# Sync local Lazarus repo to Shanghai Mac (Xcode 15.4) and run iOS 12.0 checks.
# Works both from <repo>/scripts/ and from ~/lazarus/scripts/.
#
# Usage:
#   ./shanghai-sync-check.sh [--ios-dir ios] [--target Lazarus] [--build]

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
DEFAULT_FALLBACK_REPO="/Users/zhuanghutumaihulu/Documents/ChatGPT/黑客松/Lazarus"

if [[ -n "${LAZARUS_REPO:-}" ]]; then
  LOCAL_REPO="$LAZARUS_REPO"
elif git -C "$SCRIPT_DIR/.." rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  LOCAL_REPO="$(git -C "$SCRIPT_DIR/.." rev-parse --show-toplevel)"
else
  LOCAL_REPO="$DEFAULT_FALLBACK_REPO"
fi

REMOTE_HOST="${SHANGHAI_HOST:-shanghai-mac}"
IOS_DIR="ios"
TARGET_NAME=""
RUN_BUILD=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) LOCAL_REPO="$2"; shift 2 ;;
    --ios-dir) IOS_DIR="$2"; shift 2 ;;
    --target) TARGET_NAME="$2"; shift 2 ;;
    --build) RUN_BUILD=1; shift ;;
    -h|--help)
      echo "Usage: $0 [--repo PATH] [--ios-dir REL_DIR] [--target TARGET] [--build]"
      exit 0
      ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

if [[ ! -d "$LOCAL_REPO" ]]; then
  echo "ERROR: Local repo not found: $LOCAL_REPO" >&2
  exit 1
fi

echo "==> Syncing $LOCAL_REPO -> $REMOTE_HOST:~/LazarusBuild/repo"
ssh -o BatchMode=yes "$REMOTE_HOST" 'mkdir -p "$HOME/LazarusBuild/repo" "$HOME/LazarusBuild/DerivedData"'
rsync -az --delete \
  --exclude '.git/' \
  --exclude 'DerivedData/' \
  --exclude 'build/' \
  --exclude '.build/' \
  --exclude '.swiftpm/' \
  --exclude '*.xcodeproj/' \
  --exclude '*.ipa' \
  --exclude '*.xcarchive/' \
  --exclude 'node_modules/' \
  --exclude '.DS_Store' \
  "$LOCAL_REPO/" "$REMOTE_HOST:LazarusBuild/repo/"

echo "==> Running remote iOS 12.0 check on $REMOTE_HOST (Xcode 15.4)"
ssh -o BatchMode=yes "$REMOTE_HOST" \
  "IOS_DIR=$(printf '%q' "$IOS_DIR") TARGET_NAME=$(printf '%q' "$TARGET_NAME") RUN_BUILD=$RUN_BUILD bash -s" <<'REMOTE_EOF'
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export PATH="$HOME/.local/bin:$PATH"
export LC_ALL=C

REPO="$HOME/LazarusBuild/repo"
WORK="$REPO/$IOS_DIR"
DERIVED="$HOME/LazarusBuild/DerivedData"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)

echo "Host: $(hostname) | $(xcodebuild -version | tr '\n' ' ')"
echo "XcodeGen: $(xcodegen --version)"

if [[ ! -d "$WORK" ]]; then
  echo "INFO: $WORK does not exist yet (no iOS code written yet)."
  printf 'import UIKit\n' | xcrun --sdk iphoneos swiftc -sdk "$SDK" -target arm64-apple-ios12.0 -typecheck -
  echo "PREFLIGHT_TYPECHECK_OK"
  exit 0
fi

cd "$WORK"

if [[ -f "project.yml" ]]; then
  echo "==> xcodegen generate (patching objectVersion -> 56 for Xcode 15.4)"
  xcodegen generate
  for pbx in *.xcodeproj/project.pbxproj; do
    if [[ -f "$pbx" ]]; then
      sed -i '' 's/objectVersion = 77;/objectVersion = 56;/' "$pbx"
    fi
  done
fi

PROJ=$(ls -d *.xcodeproj 2>/dev/null | head -n 1 || true)

if [[ -n "$PROJ" ]]; then
  # Multi-target Xcode project (e.g., LazarusKit static lib + Lazarus app):
  # Always use incremental xcodebuild with a shared build dir so module dependencies resolve cleanly.
  # Xcode 15.4 rejects -derivedDataPath with -target, so pass OBJROOT/SYMROOT instead.
  if [[ -z "$TARGET_NAME" ]]; then
    TARGET_NAME="${PROJ%.xcodeproj}"
  fi
  CONFIG="Debug"
  if [[ "$RUN_BUILD" -eq 1 ]]; then
    CONFIG="Release"
  fi
  echo "==> xcodebuild -project $PROJ -target $TARGET_NAME -sdk iphoneos -configuration $CONFIG (arm64, unsigned)"
  xcodebuild -project "$PROJ" -target "$TARGET_NAME" -sdk iphoneos -configuration "$CONFIG" \
    OBJROOT="$DERIVED/Build/Intermediates.noindex" SYMROOT="$DERIVED/Build/Products" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    CONFIGURATION_BUILD_DIR="$WORK/build/${CONFIG}-iphoneos" \
    build
  echo "REMOTE_XCODEBUILD_OK ($CONFIG)"
else
  # Standalone Swift files before project.yml exists
  SWIFT_FILES=()
  while IFS= read -r -d '' f; do
    SWIFT_FILES+=("$f")
  done < <(find . -name '*.swift' -not -path '*/Tests/*' -not -path '*/build/*' -not -path '*/DerivedData/*' -print0)

  if [[ ${#SWIFT_FILES[@]} -gt 0 ]]; then
    echo "==> swiftc -target arm64-apple-ios12.0 -typecheck (${#SWIFT_FILES[@]} Swift files)"
    xcrun --sdk iphoneos swiftc -sdk "$SDK" -target arm64-apple-ios12.0 -parse-as-library -typecheck "${SWIFT_FILES[@]}"
    echo "REMOTE_SWIFTC_TYPECHECK_OK"
  else
    echo "INFO: No Swift files or .xcodeproj found in $WORK yet."
  fi
fi
REMOTE_EOF
