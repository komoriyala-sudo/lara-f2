# Endorphin (fork of lara-f2)

Personal overlay fork for iPhone 17 (`iPhone18,3`) / iOS 27.0.1 (`24A446`).
Built unsigned by the repository's `build` workflow and published to the `nightly` release.

- Seven tabs: Home / Cyanide / Sign / KRW / Files / Gestalt / Settings.
- Signing: zsign + OpenSSL, built in CI from source.
- Sandbox escape: worse_query + hotd0g (Cyanide).
- Xcode 26 SDK compat patches for the Terminus HOST_VM_INFO64 layout.
- Build target: arm64 (open-source Swift 6.4.4 arm64e ptrauth codegen is incomplete).
- Overlay files (Prometheus / Hvrizxn TweakCore / Cyanide hotd0g) are now committed in-tree;
  build_ipa.sh no longer fetches them — only zsign + OpenSSL are cloned at build time.
- Lifecycle: always suspend socket carrier on background (no app-switcher panic);
  run() refuses while the watcher daemon owns KRW.
- Docs: AI_TEAM_HANDOFF.md, NEXT_BUILD.md, FACET_PORT.md.

Trigger: 2027-01-02 CI attempt.
