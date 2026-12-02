# Kiro development log

Repository and initial steering prepared by Codex. This is setup, not evidence that Kiro implemented or tested the app.

For each actual Kiro session, record the date, feature or check, relevant Spec or Hook, Git commit, what changed, and what was verified. Distinguish fixture tests, compilation, and real-device results.

## 2026-12-02: Project setup (Kiro IDE, session sess_71959786)

Task: align steering, add agent hooks, lock the v1 API contract. No app or backend code was written.

Base commit: `47ff508`. Committed and pushed to `origin/main` together with this entry ("Add steering, Kiro hooks, and v1 API contract").

Changes:
- `.kiro/steering/product.md`, `ios12.md`, `tech.md`: rewritten with user journeys, UI and privacy rules, iOS 12 API rules, and build host details. `ios12.md` now loads only for `**/*.swift` (`inclusion: fileMatch`).
- `.kiro/steering/ios-verify.md` (new, `inclusion: manual`): the `/ios-verify` command for on-demand and Release checks. IDE 1.x cannot create new Manual-trigger hooks.
- `.kiro/hooks/ios12-api-scan.json` (new): `PostFileSave` and `PostFileCreate` on `(^|/)ios/.+\.swift$`. Runs `scripts/check-ios12-apis.sh`.
- `.kiro/hooks/ios-remote-verify.json` (new): `Stop` hook with a confirm prompt. Runs `scripts/kiro-ios-verify.sh`, which wraps `scripts/shanghai-sync-check.sh`. Allows at most 3 auto-fix rounds for compiler errors.
- Hooks use the IDE 1.x `.kiro/hooks/*.json` format. Per kiro.dev, legacy `.kiro.hook` files do not run in IDE 1.x until they are migrated.
- `scripts/check-ios12-apis.sh`, `scripts/kiro-ios-verify.sh` (new). The existing `shanghai-*.sh` scripts are unchanged and newly tracked.
- `docs/api-contract.md` (new): v1 contract for `/v1/health`, `/v1/ask`, `/v1/explain-image`, `/v1/write`.

Checks and outcomes:
- Build host over SSH: macOS 14.8.9, Xcode 15.4 (15F31d), XcodeGen 2.46.0, `iPhoneOS17.5.sdk`. Pass.
- `bash -n` on all four scripts. Pass.
- Scanner on a synthetic `/tmp` fixture with 23 forbidden uses: 23 reported with `path:line:col`, exit 1. Pass.
- Scanner on a synthetic clean fixture (`option.label`, `DispatchQueue.main.async`, `asyncAfter`, `UIMenuController`, `let actor =`, forbidden names inside comments and strings): 0 reported, exit 0. Pass.
- Scanner given the path through stdin JSON with an unexpanded `{{filePath}}` argument: same 23 results. Pass.
- Stop-hook wrapper with fake build commands: rounds 1 to 3 ask for fixes, round 4 says stop; an SSH failure does not count as a round; a pass resets the counter. In a scratch repo, `--confirm` skips when `ios/` is unchanged since a pass and asks again after an edit. Pass.
- Hook JSON files and all 16 JSON examples in the contract parse. Example `sentences` (25 words or fewer) and `keyPoints` (under 12 words) are within limits. Pass.
- Real `scripts/kiro-ios-verify.sh` run against shanghai-mac at 17:55 EST: rsync and a remote preflight type-check of `import UIKit` for `arm64-apple-ios12.0` passed. `ios/` does not exist yet, so XcodeGen and `xcodebuild` were not exercised.

Not verified:
- The hooks firing inside Kiro IDE. Hooks load at session start and have not been observed running.
- The STDIN field names for file hooks and `{{filePath}}` expansion. The scanner handles both and falls back to scanning all of `ios/`.
- Whether Stop-hook `confirm` prompts appear in the IDE.
- Any compilation of app code, installation, or device test.
