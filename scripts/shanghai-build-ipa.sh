#!/usr/bin/env bash
set -euo pipefail

# Build an unsigned iOS 12.0 arm64 .ipa on Shanghai Mac (Xcode 15.4)
# and pull it back to local ~/Downloads/<Target>-unsigned.ipa for Sideloadly.
# Works both from <repo>/scripts/ and from ~/lazarus/scripts/.
#
# Usage:
#   ./shanghai-build-ipa.sh [--ios-dir ios] [--target Lazarus] [--out ~/Downloads/Lazarus-unsigned.ipa]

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
TARGET_NAME="Lazarus"
OUT_IPA=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) LOCAL_REPO="$2"; shift 2 ;;
    --ios-dir) IOS_DIR="$2"; shift 2 ;;
    --target) TARGET_NAME="$2"; shift 2 ;;
    --out) OUT_IPA="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 [--repo PATH] [--ios-dir ios] [--target Lazarus] [--out PATH]"
      exit 0
      ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$OUT_IPA" ]]; then
  OUT_IPA="$HOME/Downloads/${TARGET_NAME}-unsigned.ipa"
fi

"$SCRIPT_DIR/shanghai-sync-check.sh" --repo "$LOCAL_REPO" --ios-dir "$IOS_DIR" --target "$TARGET_NAME" --build

echo "==> Packaging unsigned .ipa on $REMOTE_HOST"
REMOTE_SHA=$(ssh -o BatchMode=yes "$REMOTE_HOST" \
  "IOS_DIR=$(printf '%q' "$IOS_DIR") TARGET_NAME=$(printf '%q' "$TARGET_NAME") bash -s" <<'REMOTE_EOF'
set -euo pipefail
export LC_ALL=C
WORK="$HOME/LazarusBuild/repo/$IOS_DIR"
APP="$WORK/build/Release-iphoneos/${TARGET_NAME}.app"
if [[ ! -d "$APP" ]]; then
  echo "ERROR: Built app not found at $APP" >&2
  exit 1
fi
BIN="$APP/$TARGET_NAME"
if [[ -f "$BIN" ]]; then
  file "$BIN" >&2
  otool -l "$BIN" | grep -A 5 -E "LC_VERSION_MIN_IPHONEOS|LC_BUILD_VERSION" >&2 || true
fi
STAGE="$WORK/build/ipa-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE/Payload"
cp -R "$APP" "$STAGE/Payload/"
(cd "$STAGE" && zip -qr "${TARGET_NAME}-unsigned.ipa" Payload)
shasum -a 256 "$STAGE/${TARGET_NAME}-unsigned.ipa" | awk '{print $1}'
REMOTE_EOF
)

echo "==> Pulling unsigned .ipa to $OUT_IPA (remote SHA-256: $REMOTE_SHA)"
mkdir -p "$(dirname "$OUT_IPA")"
ssh -o BatchMode=yes "$REMOTE_HOST" \
  "cat \"\$HOME/LazarusBuild/repo/$IOS_DIR/build/ipa-stage/${TARGET_NAME}-unsigned.ipa\"" > "$OUT_IPA"

LOCAL_SHA=$(shasum -a 256 "$OUT_IPA" | awk '{print $1}')
echo "Local  SHA-256: $LOCAL_SHA"
if [[ "$LOCAL_SHA" != "$REMOTE_SHA" ]]; then
  echo "ERROR: SHA-256 mismatch!" >&2
  exit 1
fi

ls -lh "$OUT_IPA"
echo "IPA_READY_FOR_SIDELOADLY: $OUT_IPA"
