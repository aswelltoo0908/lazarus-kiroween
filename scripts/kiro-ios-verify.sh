#!/usr/bin/env bash
set -uo pipefail

# Kiro Stop-hook wrapper around shanghai-sync-check.sh. Compatible with macOS bash 3.2.
#
# Usage:
#   ./scripts/kiro-ios-verify.sh            Debug build check of ios/ on shanghai-mac
#   ./scripts/kiro-ios-verify.sh --build    Release build check
#   ./scripts/kiro-ios-verify.sh --confirm  Print the hook's confirm-prompt JSON; {"skip": true} when
#                                           ios/ is missing or unchanged since the last pass
#   ./scripts/kiro-ios-verify.sh --reset    Clear the pass marker and the auto-fix round counter
#
# Exit 0 on pass. Exit 1 on failure, with errors on stderr for the agent.
# Compiler-error failures count toward a limit of 3 consecutive auto-fix rounds; a pass resets it.
# State lives in .git/kiro-ios-verify/ (never committed). Override with KIRO_IOS_VERIFY_STATE.

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$ROOT"

MAX_ROUNDS=3
CHECK_CMD="${LAZARUS_SYNC_CHECK:-$ROOT/scripts/shanghai-sync-check.sh}"
GIT_DIR_ABS="$(git rev-parse --absolute-git-dir 2>/dev/null || true)"
STATE_DIR="${KIRO_IOS_VERIFY_STATE:-${GIT_DIR_ABS:-${TMPDIR:-/tmp}}/kiro-ios-verify}"

MODE="run"
BUILD_FLAG=""
for arg in "$@"; do
  case "$arg" in
    --confirm) MODE="confirm" ;;
    --reset) MODE="reset" ;;
    --build) BUILD_FLAG="--build" ;;
    -h|--help) sed -n '4,16p' "$0"; exit 0 ;;
    *) echo "Unknown arg: $arg" >&2; exit 2 ;;
  esac
done

fingerprint() {
  find ios -type f -not -path '*/build/*' -not -path '*/DerivedData/*' \
    -not -path '*/.build/*' -not -path '*/.swiftpm/*' \
    -not -path '*.xcodeproj/*' -not -name '.DS_Store' | LC_ALL=C sort |
    while IFS= read -r f; do shasum -a 256 "$f"; done | shasum -a 256 | awk '{print $1}'
}

rounds_used() {
  cat "$STATE_DIR/rounds" 2>/dev/null || echo 0
}

if [[ "$MODE" == "reset" ]]; then
  rm -f "$STATE_DIR/last-pass" "$STATE_DIR/rounds"
  echo "kiro-ios-verify: state cleared"
  exit 0
fi

if [[ "$MODE" == "confirm" ]]; then
  if [[ ! -d ios ]]; then
    echo '{"skip": true}'
    exit 0
  fi
  if [[ -f "$STATE_DIR/last-pass" && "$(cat "$STATE_DIR/last-pass")" == "$(fingerprint)" ]]; then
    echo '{"skip": true}'
    exit 0
  fi
  NOTE=""
  if (( $(rounds_used) >= MAX_ROUNDS )); then
    NOTE=" The auto-fix limit is reached, so errors will be reported, not fixed."
  fi
  printf '{"question": "ios/ changed since the last passing check. Run the iOS 12 build check on shanghai-mac? It takes a few minutes.%s", "options": [{"id": "run", "label": "Run check", "run": true}, {"id": "skip", "label": "Not now", "run": false}]}\n' "$NOTE"
  exit 0
fi

mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/last-run.log"
REV="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
DIRTY="no"
if [[ -n "$(git status --porcelain -- ios 2>/dev/null)" ]]; then DIRTY="yes"; fi
FP=""
if [[ -d ios ]]; then FP="$(fingerprint)"; fi

echo "kiro-ios-verify: local revision $REV, uncommitted ios/ changes: $DIRTY, mode: ${BUILD_FLAG:-debug}"

# shellcheck disable=SC2086  # BUILD_FLAG is empty or one word
if "$CHECK_CMD" --ios-dir ios $BUILD_FLAG >"$LOG" 2>&1; then
  if [[ -n "$FP" ]]; then echo "$FP" > "$STATE_DIR/last-pass"; fi
  echo 0 > "$STATE_DIR/rounds"
  grep -E '^(Host:|XcodeGen:|INFO:)|_OK' "$LOG" || true
  echo "kiro-ios-verify: PASS (compile only; not an install or device test). Log: $LOG"
  exit 0
fi

ERRORS="$(grep -E ':[0-9]+(:[0-9]+)?: (fatal )?error:|^xcodebuild: error:|^error: ' "$LOG" |
  sed -E 's#[^ :]*/LazarusBuild/repo/##' | LC_ALL=C sort -u | head -n 40)"

if [[ -z "$ERRORS" ]]; then
  {
    echo "kiro-ios-verify: FAILED without compiler errors (SSH, rsync, XcodeGen, or project setup). Do not change Swift code; report this to the user."
    tail -n 20 "$LOG"
    echo "Full log: $LOG"
  } >&2
  exit 1
fi

ROUNDS=$(( $(rounds_used) + 1 ))
echo "$ROUNDS" > "$STATE_DIR/rounds"
{
  if (( ROUNDS > MAX_ROUNDS )); then
    echo "kiro-ios-verify: compiler errors remain after $MAX_ROUNDS auto-fix rounds. Stop editing and report these errors to the user. Clear with ./scripts/kiro-ios-verify.sh --reset."
  else
    echo "kiro-ios-verify: compiler errors (auto-fix round $ROUNDS of $MAX_ROUNDS). Fix only these errors, following .kiro/steering/ios12.md."
  fi
  echo "$ERRORS"
  echo "Full log: $LOG"
} >&2
exit 1
