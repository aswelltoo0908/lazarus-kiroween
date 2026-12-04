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

## 2026-12-03: Visual intelligence, screenshot risk guidance (Kiro spec, session not recorded)

Task: implement the `.kiro/specs/visual-intelligence` spec (`requirements.md`, `design.md`, `tasks.md`). Kiro orchestrated the spec, and Kiro spec-task-execution sub-agents executed tasks 1 to 15.

Base commit: local `git rev-parse HEAD` was `ad9b78b8751a694b48882415eb1ac5d11f4b2e4e` for every run. `ios/` was entirely untracked for every run (`git status --porcelain ios/` printed `?? ios/`), so `ios/` had uncommitted changes for each build host check (task 12 runs 1 to 3 and task 15.3). The changes were not yet committed when this entry was written.

Changes:
- Task 1.2: `.gitignore` gained `ios/build/`, `ios/*.xcodeproj/`, `.build/`, `.swiftpm/`.
- Task 1.3: `scripts/shanghai-sync-check.sh` rsync gained `--exclude '.build/'` and `--exclude '.swiftpm/'` (lines 51 to 52).
- Task 1.3: `scripts/check-ios12-apis.sh` line 42, the `find ios` fallback gained `-not -path '*/.build/*' -not -path '*/.swiftpm/*'`.
- Task 1.3: `scripts/kiro-ios-verify.sh` `fingerprint()` gained the same two filters (line 39).
- Task 1.3: `.kiro/steering/tech.md` rsync exclusion list now includes `.build/` and `.swiftpm/`.
- `ios/LazarusKit` (new SwiftPM package). `Sources/LazarusKit`: `Models`, `TextRules`, `UnknownResult`, `ActionParser`, `ResponseValidator`, `APIModels`, `Fixtures`, `MockAPI`, `Copy`, `ResultPresentation`, `APIClient`, `DeviceToken`, `TokenStore`, `AnalysisService`. `Platform`: `ImageDownscaler`, `KeychainTokenStorage`. 14 test files in `Tests/LazarusKitTests`.
- `ios/project.yml` (new).
- `ios/Lazarus` app (new): `AppDelegate`, `AppSettingsStore`, `Info.plist`, `LaunchScreen.storyboard`, UI helpers, `RiskBannerView`, `RetryStateView`, `SpeechReader`, `ResultCardViewController`, `SettingsViewController`, `PreviewViewController`, `HomeViewController`.
- Task 12 fix: `scripts/shanghai-sync-check.sh` line 110 replaced `-derivedDataPath "$DERIVED"` with `OBJROOT="$DERIVED/Build/Intermediates.noindex" SYMROOT="$DERIVED/Build/Products"`, because `xcodebuild` rejects `-derivedDataPath` without `-scheme`. A comment explains this at lines 99 to 100.
- Task 12 build host change: installed the iOS 17.5 platform on shanghai-mac with `xcodebuild -downloadPlatform iOS` (2026-12-03 05:07:31Z to 06:01:03Z, runtime 21F79, 7.34 GB), because ibtool could not compile `LaunchScreen.storyboard` without it.

Checks and outcomes:
- Task 1.3: `bash -n` on the three edited scripts. Pass.
- Task 12, remote Debug build run 1 (`./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus`, Xcode 15.4 15F31d, XcodeGen 2.46.0), 2026-12-03T04:51:25Z: exit 64, `xcodebuild: error: The flag -scheme, -testProductsPath, or -xctestrun is required when specifying -derivedDataPath.` Fail (script bug, fixed as above).
- Task 12, run 2, 2026-12-03T05:05:51Z: exit 65. All 23 Swift files compiled with 0 errors and 0 warnings; the build failed on `LaunchScreen.storyboard: error: iOS 17.5 Platform Not Installed.` Fail (fixed by the platform install).
- Task 12, run 3, 2026-12-03T06:04:13Z: exit 0, `** BUILD SUCCEEDED **`, `REMOTE_XCODEBUILD_OK (Debug)`. objectVersion 56; LazarusKit linked as static `libLazarusKit.a`; no `.framework` in the app. Pass.
- Task 15.1, `swift test --scratch-path /tmp/lazarus-151-build` in `ios/LazarusKit` (Swift 6.4.2, 2026-12-03T08:33:09Z to 08:33:36Z): 213 XCTest tests, 0 failures, exit 0. Properties 1, 2 and 3 each passed 1000 cases with the default base seed 5494772256969413425. First run, no reruns. Pass. Earlier checkpoints (tasks 6, 9 and 14) also reported 213 tests, 0 failures.
- Task 15.2, `./scripts/check-ios12-apis.sh`, 2026-12-03T08:34:55Z: exit 0, `ios12-api-scan: OK (47 file(s))`, zero violations, first run. Pass.
- Task 15.3, remote Release build (`./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus --build`, 2026-12-03T08:53:05Z to 08:53:57Z): exit 0, `** BUILD SUCCEEDED **`, `REMOTE_XCODEBUILD_OK (Release)`, 0 errors, 0 warnings, first run. Binary arm64, minos 12.0, sdk 17.5; LazarusKit statically linked; no `.framework` bundles; the app embeds only Apple's `libswift*.dylib` runtime (deployment target below 12.2); unsigned. Pass.
- Task 15.4, repository hygiene: `ios/Lazarus.xcodeproj/` and `ios/LazarusKit/.build/` show as ignored; `.swiftpm/` is matched by the `.gitignore` rule; no `.ipa`, provisioning profile, signing key, or signed build is tracked, staged, or pending; every `LAZARUS-JUDGE-` hit is the pattern itself or a synthetic `LAZARUS-JUDGE-TEST-...` code; no secrets found in the pending files. Pass.

Incidents:
- The local data volume filled up during task 13.6 (about 136 MiB free).
- iCloud offloaded `.git/HEAD` and `.git/config` for a while.
- Task 13.7 was retried four times until at least 2 GB was free.
- The task 13.6 string change ("Selected photo") was tested later, during task 13.7: `ResultPresentationTests` 29 passed.

Not verified:
- No signed installation and no on-device run were performed. Sideloadly and the iPhone 6 were not used.
- Whether the Kiro hooks fired during this session: not recorded.

## 2026-12-03: Voice assistant, writing help, reminders (Kiro spec, session not recorded)

Task: implement the `.kiro/specs/voice-assistant` spec (`requirements.md`, `design.md`, `tasks.md`; spec #2). Kiro orchestrated the spec, and Kiro spec-task-execution sub-agents executed its tasks. No other tool did this work.

Base commit: local `git rev-parse HEAD` was `5fc4d7d4dfcd7de2109319944914458bcdb33e8a`. `ios/` had uncommitted changes at both build host checks: 54 changed paths (13 modified, 41 untracked) in `git status --porcelain ios`. The build host copy has no `.git`. `.kiro/specs/voice-assistant/` is also untracked. The changes were not yet committed when this entry was written.

Changes (from `git status --porcelain` and `.kiro/specs/voice-assistant/tasks.md`):
- `ios/LazarusKit` additions: `Copy` strings, `ClippedText`, `History`, `AskModels` and `WriteModels`, `AskValidator` and `WriteValidator`, `AskFixtures` and `WriteFixtures`, `MockAPI` ask/write routing, `APIClient` ask/write, `ResultPresentation` voice and write context, `AskService` and `WriteService`, `SavePlan` (draft helpers, `SaveItem` recurrence and days). `ActionParser.swift` also shows as modified.
- LazarusKit tests: 23 new or extended test files in `Tests/LazarusKitTests`, including 12 property tests (ask totality, ask unknown, ask valid, clarification, clipped text, history, MockAPI routing, reminder fixture, save plan, write request, write totality, write validation).
- App layer, `ios/Lazarus`: `Info.plist` usage strings, onboarding flag in `AppSettingsStore`, `OnboardingViewController`, tab bar with Visual, Voice, Write and Settings (`AppDelegate`, `TabActivityStopping`), `SpeechListener`, `VoiceViewController`, `EventKitSaving`, `ConfirmationCardViewController`, `SpeechReader` language option, `WriteResultCardView`, `WriteViewController`, review controls in `ResultCardViewController`. `HomeViewController`, `PreviewViewController` and `SettingsViewController` were also modified.

Checks and outcomes:
- `swift test` in `ios/LazarusKit`: Executed 332 tests, 0 failures. Pass.
- `./scripts/check-ios12-apis.sh` (API_Scan): `ios12-api-scan: OK (88 file(s))`. Pass.
- Debug build host check (`./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus`): exit 0, `REMOTE_XCODEBUILD_OK (Debug)`. `ios/` dirty: yes, 54 changed paths. One warning: `EventKitSaving.swift:39` has a non-exhaustive switch over `EKAuthorizationStatus` on the iOS 17.5 SDK; `@unknown default` handles it. Pass.
- Release build host check (`./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus --build`): exit 0, `REMOTE_XCODEBUILD_OK (Release)`. `ios/` dirty: yes, 54 changed paths. Pass.
- Repository hygiene: no signing keys, provisioning profiles, signed builds, `.ipa` files, or real invite codes in tracked or new files; only synthetic demo codes. `.gitignore` has no `*.pem`, `*.key`, `*.cer` or `*.keystore` rules; none of those files are present. Pass.

Not verified:
- No signed installation (Sideloadly) and no on-device run were performed. No device result is claimed.
- Microphone, speech recognition, EventKit writes, speaker routing, and Dynamic Type at the largest size are verified only by that user step on the iPhone 6.
- Whether the Kiro hooks fired during this session: not recorded.

## 2026-12-04: Final documentation and Settings convenience
Task: rewrite `README.md` (live judge portal, three capabilities, backend, verification commands, links) and add a "Use Official Cloud URL" button to `SettingsViewController`. The button fills the official Lambda URL, saves it, and switches to live mode. `AppSettingsStore` is unchanged.
Base commit: `5c93b4b`; `ios/` had uncommitted changes (the Settings button).
Checks: `swift test` in `ios/LazarusKit`: 332 tests, 0 failures. `check-ios12-apis.sh`: OK (88 files). Debug build host check: `REMOTE_XCODEBUILD_OK (Debug)`. README contains no forbidden Apple/Siri names.
Not verified: the new button was not run on a device or in the simulator; no UI test covers it.

## 2026-12-04: V6 Omnibar iOS hub, mascot, and cloud-brain-prompts spec (Kiro IDE, session sess_e7cbc8df)
Task: verify, document, and push the uncommitted V6 iOS work and the `cloud-brain-prompts` spec. This session did not write the iOS code or the spec; it ran the checks, updated `README.md` and this log, and made the commit.
Base commit: `cb95a74` (local `main` equal to `origin/main`). `ios/` had uncommitted changes: 8 modified and 9 new files.
Changes:
- `ios/Lazarus`: new `AssistantHubViewController` (Ask tab, V6 Unified Multimodal Omnibar), `MascotCompanionView` (idle, working, done), and `SplashIntroView`. `AppDelegate` now has the tabs Ask, Visual, Write, Settings, uses the official cloud endpoint in live mode on first launch, and handles a `lazarus://` URL scheme. `ConfirmationCardViewController` gained an `onSaved` callback after EventKit saves. Also changed: `PreviewViewController` (optional photo question), `ResultCardViewController`, `UI/Palette` (warm white and amber), `Info.plist` (photo library usage string, URL scheme), and 5 synthetic sample photos in `Resources/`.
- `ios/LazarusKit`: new `TurnService` (`/v1/turn` request builder, parser, fixture mode). `APIClient` gained `turn` and an optional `question` for explain-image; `AnalysisService` passes the question through and resends it on Retry.
- `.kiro/specs/cloud-brain-prompts/`. Its `backend/src/prompts.ts` edit is not in this commit: a fast-forward to `cb95a74` at 15:06 EST, run outside this session, replaced the uncommitted file with the `origin/main` version. A byte-exact copy (blob `88d7d98`) is kept outside the repository.
- `backend/dist/fixtures/mascot_*`: build copies of `backend/eval/fixtures/mascot_*`.
Checks:
- `./scripts/check-ios12-apis.sh`: `ios12-api-scan: OK (92 file(s))`, exit 0. Pass.
- `(cd ios/LazarusKit && swift test)` (Swift 6.4.2, 21:03:43Z to 21:15:23Z): 332 tests, 0 failures, exit 0. Pass. No test covers `TurnService` yet.
- XcodeGen on a skeleton copy of `ios/`: the 4 new Swift files are in Sources and the 5 JPEGs in Resources, objectVersion 56. `project.yml` needed no change. Pass.
- Local type-check, not a build: `swiftc -typecheck` for `arm64-apple-ios12.0` with the local iPhoneOS 27.2 SDK, LazarusKit plus all 25 app Swift files: 0 errors, one known warning (`EventKitSaving.swift:39`, non-exhaustive switch). Pass.
- Staged files: no `.env`, `node_modules`, `.ipa`, provisioning profile, signing key, or judge invite code. Pass.
Not verified: a build-host build with Xcode 15.4 of this revision, signed installation, and any on-device run (EventKit saves, microphone, speech, live `/v1/turn` calls). `/v1/turn` is not yet in `docs/api-contract.md`.
Open review findings: `lazarus://voice` starts dictation without a tap in the app; `makeExplainRequest` clips `question` to 1,000 characters, but the contract and backend allow 300; the hub uses 27 fixed-size fonts instead of Dynamic Type.
Incident: the repository lives in iCloud-synced Documents. With the disk nearly full, iCloud evicted working files and most of `.git`, and git failed from about 15:14 to 16:00 EST until the files downloaded again.
