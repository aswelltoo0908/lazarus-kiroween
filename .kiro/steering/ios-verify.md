---
inclusion: manual
---

# iOS 12 build check on shanghai-mac

Use when `ios/` changed or before a release build.

1. Run `./scripts/kiro-ios-verify.sh` for Debug, or `./scripts/kiro-ios-verify.sh --build` for Release. Use `./scripts/shanghai-build-ipa.sh` only when an `.ipa` is needed.
2. Compiler errors: fix only the reported errors, following `.kiro/steering/ios12.md`, then re-run. Stop after 3 failed rounds and report the remaining errors to the user.
3. SSH, rsync, or XcodeGen failures: do not change Swift code. Report the failure.
4. Record the revision, command, and outcome in `docs/KIRO_LOG.md`. A passing build is compile evidence only, not an install or device test.
