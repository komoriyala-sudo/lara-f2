# Endorphin (fork of lara-f2)

Personal overlay fork for iPhone 17 (`iPhone18,3`) / iOS 27.0.1 (`24A446`).
Built unsigned by the repository's `build` workflow and published to the `nightly` release.

- Seven tabs: Home / Cyanide / Sign / KRW / Files / Gestalt / Settings.
- Signing: zsign + OpenSSL, built in CI from source.
- Sandbox escape: worse_query + hotd0g (Cyanide).
- Xcode 26 SDK compat patches for the Terminus HOST_VM_INFO64 layout.
- Build target: arm64 (open-source Swift 6.4.4 arm64e ptrauth codegen is incomplete).
- Prometheus overlay at build time: Fluidity wallpaper zoom, SavedConfigStore replay,
  LiquidGlassStateStore, 2370-entry trilingual Localizable.strings.
- Hvrizxn TweakCore overlay: TCVirtualFS + TCDeb (.deb installer) + 3 shim dylibs,
  TCInjector (RemoteCall dlopen), TweakCoreView, watcher daemon (`--tc-watcher`).
- Lifecycle: always suspend socket carrier on background (no app-switcher panic);
  run() refuses while watcher owns KRW.
- Files page: one-tap download of FilzaJailed27 (Filza 5.0.1 + sandbox-escape injection).
- Docs: AI_TEAM_HANDOFF.md, NEXT_BUILD.md, FACET_PORT.md.

Trigger: 2026-12-30 noon CI attempt.
