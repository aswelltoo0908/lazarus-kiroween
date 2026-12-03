---
inclusion: always
---

# Development workflow

- Write a small Kiro Spec with acceptance criteria before implementing the first feature.
- Keep the app and test fixtures independent of signing credentials. Use a fixed synthetic response before wiring a live backend, and label fixture runs clearly (`source: "fixture"` in the API contract).
- `docs/api-contract.md` v1 is locked. The iOS app, the `/demo` web app, and the Lambda backend implement it identically. Breaking changes need `/v2`.
- Do not commit secrets, judge invite codes, provisioning profiles, signing keys, or signed device builds.
- Keep useful Kiro specs and hooks in version control (`.kiro/` is tracked). Record the actual task, change, check, and outcome in docs/KIRO_LOG.md; do not label work done by other tools as Kiro work.

## Build host
- `ssh shanghai-mac`: macOS 14.8.9, Xcode 15.4 (15F31d), XcodeGen 2.46.0, `iPhoneOS17.5.sdk`. Verified 2026-12-02.
- `./scripts/shanghai-sync-check.sh --ios-dir ios [--target Lazarus] [--build]` rsyncs the repo (without `.git/`, `build/`, `.build/`, `.swiftpm/`, `*.xcodeproj/`) to `~/LazarusBuild/repo`, runs `xcodegen generate`, then an incremental unsigned `xcodebuild` (Debug; `--build` means Release). Before `ios/` exists it only type-checks `import UIKit` for `arm64-apple-ios12.0`.
- `./scripts/shanghai-build-ipa.sh [--target Lazarus]` runs the Release check, zips `Payload/` into `~/Downloads/<Target>-unsigned.ipa`, and verifies the SHA-256 for Sideloadly.
- `SHANGHAI_HOST` and `LAZARUS_REPO` override the host and the local repo path.
- The build host copy has no `.git`. Record the local `git rev-parse HEAD` and whether `ios/` had uncommitted changes with every result.

## Kiro hooks
- `.kiro/hooks/ios12-api-scan.json`: after the agent saves or creates `ios/**/*.swift`, runs `./scripts/check-ios12-apis.sh` and reports `path:line:col` violations.
- `.kiro/hooks/ios-remote-verify.json`: when the agent stops and `ios/` changed since the last pass, asks, then runs `./scripts/kiro-ios-verify.sh` (wraps the sync check, at most 3 auto-fix rounds for compiler errors). Run `/ios-verify` for an on-demand or Release (`--build`) check.
- File hooks fire only on agent edits, not on manual editor saves.

## Xcode project (`ios/project.yml`)
- Xcode 15.4 cannot open `objectVersion = 77;` projects. Patch to 56 in `options.postGenCommand`, for example `sed -i '' 's/objectVersion = 77;/objectVersion = 56;/' Lazarus.xcodeproj/project.pbxproj`. The sync script also patches after generating. Confirm the command's working directory on the first `xcodegen generate`.
- Unsigned device build: `xcodebuild -project Lazarus.xcodeproj -target <Target> -sdk iphoneos -configuration Debug|Release ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`, with `IPHONEOS_DEPLOYMENT_TARGET = 12.0` (`arm64-apple-ios12.0`).
- `LazarusKit` is a static library (`type: library.static`, `MACH_O_TYPE: staticlib`), linked into the app. Ship no dynamic frameworks of our own, so Sideloadly free-account re-signing never hits `dyld: Library not loaded` on iOS 12.
