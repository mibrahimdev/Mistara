# Tasks: Linux Support & Multi-Platform Release Workflow

Companion plan: [linux-plan.md](linux-plan.md).

## Phase 1 — Platform Abstraction & Core Decoupling

- [ ] **Create `Platform.swift`** with OS-aware helpers:
  - [ ] Conditional `Darwin` / `Glibc` import for `open`, `close`, `flock`, `socket`, `errno`, `strerror`.
  - [ ] `defaultCacheDirectory`: `MISTARA_CACHE` env var, else macOS `~/Library/Caches/Mistara`, else Linux `$XDG_CACHE_HOME/mistara` or `~/.cache/mistara`.
  - [ ] `defaultLockFile`: derived from `Machine.cache` (`<cache-parent>/Mistara.lock` or inside cache dir).
  - [ ] `defaultAndroidHome`: `ANDROID_HOME` → `ANDROID_SDK_ROOT` → macOS `~/Library/Android/sdk` / Linux `~/Android/Sdk`.
  - [ ] `findJavaHome()`: check `JAVA_HOME`, then macOS `/usr/libexec/java_home` + Android Studio JBR, or Linux `which java` + `/usr/lib/jvm/*` + Android Studio JBR.
  - [ ] `findTool(_ name: String)`: search `PATH` (including `/opt/homebrew/bin` only on macOS, `~/.local/bin` on both).
  - [ ] `compileJavaPath()`: locate `Compile.java` next to executable, in `../Resources/` (macOS bundle), or in `../share/mistara/` (Linux tarball).
- [ ] **Update `Renderer.swift`** to use `Platform` helpers (lock file, `android` lookup, `JAVA_HOME`, `ANDROID_HOME`, OS-appropriate error messages instead of "This Mac" / `brew install`).
- [ ] **Update `Quick.swift`** to use `Platform` helpers (`socket`, `findJavaHome()`, `compileJavaPath()`).
- [ ] **Update `Machine.swift`** to use `Platform.defaultCacheDirectory`, handle missing `UserDefaults` domain cleanly on Linux, and resolve `ssh`/`rsync` via `PATH` or `/usr/bin/env`.

## Phase 2 — Portable Image Decoding & Core Library Split

- [ ] **Decouple geometry types in `Measure.swift`**:
  - [ ] Replace `CGPoint`, `CGSize`, `CGRect` in core models (`Box`, `Frame`, `measure`) with lightweight Foundation/stdlib structs (or conditional `CoreGraphics` typealiases).
  - [ ] Replace `DispatchQueue.concurrentPerform` (`Measure.swift:444`) with a portable concurrent map (Swift `TaskGroup` or `OperationQueue` / sequential fallback) tested on Linux.
- [ ] **Introduce portable `Bitmap` struct** (`width: Int`, `height: Int`, `rgba: [UInt8]`):
  - [ ] macOS implementation backed by `ImageIO` / `CoreGraphics`.
  - [ ] Linux implementation backed by chosen PNG decoder (recommended: vendored single-header `stb_image.h` as a small C target, zero runtime dependencies).
- [ ] **Update `Measure.swift` (`Frame`)** to load PNGs and crop using `Bitmap` instead of `CGImage` / `CGImageSourceCreateWithURL`.
- [ ] **Update `Review.swift` (`Pixels`)** to initialize directly from `Bitmap` instead of `CGImage` / `CGContext`.
- [ ] **Isolate CLI entry point**:
  - [ ] Remove `AppKit` / `SwiftUI` imports from `Measure.swift` and `Review.swift`.
  - [ ] Gate `--sheet` rendering behind `#if canImport(SwiftUI)` (on Linux, print a clear unsupported message and exit with code `2`).
  - [ ] Extract `@main` CLI dispatcher into a dedicated file (`CLI.swift` or `Sources/mistara/main.swift`).
  - [ ] Keep macOS GUI (`Mistara.swift`, `Look.swift`, `Sheet.swift`) building against `MistaraCore`.

## Phase 3 — Swift Package Manager & Portable Build/Test

- [ ] **Add `Package.swift`** defining:
  - [ ] Optional C target (e.g., `CStbImage`) if using `stb_image.h`.
  - [ ] `MistaraCore` library target (all cross-platform Swift files).
  - [ ] `mistara` executable target (CLI entry point depending on `MistaraCore`).
  - [ ] Resource/packaging convention for `Compile.java`.
- [ ] **Keep macOS `Mistara.app` build working**:
  - [ ] Update `build.sh` to build `Mistara.app` cleanly on macOS (either calling `swift build` for the core/CLI or compiling all targets including `Look.swift`/`Sheet.swift`/`Mistara.swift`).
  - [ ] Verify `--version`, GUI launch, `--shot`, `--sheet`, and `Info.plist`/icon remain intact.
- [ ] **Port `test.sh` to portable `bash`**:
  - [ ] Replace `#!/bin/zsh` and zsh-only syntax (`print -r`, `${var:t}`, `${0:A:h}`, `sed -i ""`) with portable `bash` + POSIX utilities.
  - [ ] Gate macOS-only checks (`plutil` / `Mistara.icns` inside `.app`) behind `uname -s == Darwin`.
  - [ ] Ensure `test.sh` accepts a binary path (or auto-detects `Mistara.app/Contents/MacOS/Mistara` vs `.build/release/mistara`).
- [ ] **Verify on Linux**:
  - [ ] `swift build -c release` succeeds with zero warnings/errors.
  - [ ] All non-macOS tests in `./test.sh` pass on Ubuntu 24.04.
  - [ ] Smoke-test `mistara list`, `mistara check`, `mistara plan`, `mistara classes`, `mistara cleared`, and `mistara --version`.
  - [ ] (With Android SDK + `android` CLI) smoke-test `mistara review` against a sample Compose project on Linux.

## Phase 4 — Multi-Platform CI & Release Workflow

- [ ] **Update `.github/workflows/test.yml`**:
  - [ ] Add `ubuntu-24.04` job running `swift build` and `./test.sh`.
  - [ ] Keep `macos` job running `./build.sh` and `./test.sh` (preserve private-repo cost guard if needed).
- [ ] **Create `.github/workflows/release.yml`**:
  - [ ] Trigger on `push.tags: ["v*"]` and `workflow_dispatch` (with `dry_run` boolean input).
  - [ ] Single source of truth for version string (verify tag `vX.Y.Z` matches `Mistara --version` or fail fast).
  - [ ] Job `build-macos` (`arm64`): build `Mistara.app`, run `./test.sh`, zip with `ditto -c -k --keepParent` as `mistara-<ver>-macos-arm64.zip`, upload artifact.
  - [ ] Job `build-linux` matrix (`x86_64` on `ubuntu-24.04`, `arm64` on `ubuntu-24.04-arm`): install Swift, `swift build -c release` (test `--static-swift-stdlib`), run `./test.sh`, package `mistara` + `Compile.java` + `LICENSE` + `README.md` as `mistara-<ver>-linux-<arch>.tar.gz`, upload artifact.
  - [ ] Job `publish` (`needs: [build-macos, build-linux]`, `permissions: contents: write`): skip on `dry_run`, download all artifacts, generate `SHA256SUMS.txt`, extract release notes from `CHANGELOG.md` (with fallback to auto-generated notes), and publish GitHub Release via `softprops/action-gh-release@v2` (auto-flag prerelease when tag contains `-`).
- [ ] **Dry-run the release workflow** via `workflow_dispatch` with `dry_run: true` and inspect all generated archives.
- [ ] **Optional hardening (follow-up)**:
  - [ ] Add macOS Developer ID code signing & notarization via GitHub Secrets.
  - [ ] Add macOS `x86_64` build if Intel Mac support is requested.
  - [ ] Add checksum verification instructions & Homebrew/AUR/install script snippets.

## Phase 5 — Documentation & First Multi-Platform Release

- [ ] **Update `README.md`**:
  - [ ] Document Linux requirements (`android` CLI, Android SDK, JDK 17+, supported distros).
  - [ ] Add download/install instructions for GitHub Release artifacts (macOS `.zip` and Linux `.tar.gz`).
  - [ ] Note current Linux scope (CLI-only; GUI is macOS-only; `--sheet` status).
- [ ] **Update `CHANGELOG.md`** with Linux support and multi-platform release entry.
- [ ] **Tag and verify first release** (e.g., `v0.2.0-alpha` or `v0.2.0`):
  - [ ] Confirm GitHub Release has macOS + Linux (`x86_64`, `arm64`) archives + `SHA256SUMS.txt`.
  - [ ] Download and run `mistara --version` and `mistara check` from each published archive.
