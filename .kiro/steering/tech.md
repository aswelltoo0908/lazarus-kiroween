---
inclusion: always
---

# Development workflow

- Write a small Kiro Spec with acceptance criteria before implementing the first feature.
- Keep the app and test fixtures independent of signing credentials. Use a fixed synthetic response before wiring a live backend, and label fixture runs clearly.
- Verify the same Git revision on the Xcode 15.4 build host. Do not commit secrets, provisioning profiles, signing keys, or signed device builds.
- Keep useful Kiro specs and hooks in version control. Record the actual task, change, check, and outcome in docs/KIRO_LOG.md; do not label work done by other tools as Kiro work.
