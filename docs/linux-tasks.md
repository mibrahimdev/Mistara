# Tasks: Linux Support & Multi-Platform Release Workflow

Companion plan: [linux-plan.md](linux-plan.md).

## Phase 1 — Version Source of Truth & Platform Abstraction

- [x] **Create single source of truth for version**:
  - [x] Add `VERSION` file (or `Version.swift` with `enum MistaraVersion { static let current = "0.1.0" }`).
  - [x] Update `Command.version` (`Review.swift:7`) to use `MistaraVersion.current` instead of relying solely on `Bundle.main.infoDictionary` (which returns `"?"` on Linux).
  - [x] Update `build.sh` to inject the same version into `Mistara.app/Contents/Info.plist`.
- [x] **Create `Platform.swift`** with OS-aware helpers:
  - [x] Conditional `Darwin` / `Glibc` / `Musl` import for `open`, `close`, `flock`, `chmod`, `realpath`, `free`, `usleep`, `pow`, `setvbuf`, `signal`, and Unix sockets.
  - [x] `defaultCacheDirectory`: `MISTARA_CACHE` → macOS `~/Library/Caches/Mistara` / Linux `$XDG_CACHE_HOME/mistara` or `~/.cache/mistara`.
  - [x] `defaultLockFile`: macOS `~/Library/Caches/Mistara.lock` (preserves compatibility with existing macOS builds); Linux `<cache>/mistara.lock`. Ensure parent directory exists before `open()`.
  - [x] `defaultAndroidHome`: `ANDROID_HOME` → `ANDROID_SDK_ROOT` → macOS `~/Library/Android/sdk` / Linux `~/Android/Sdk`.
  - [x] `findJavaHome(minVersion: Int?)`: check `JAVA_HOME`, then macOS (`/usr/libexec/java_home`, `/Applications/Android Studio.app/Contents/jbr/Contents/Home`) or Linux (`java` in `PATH` resolved via `realpath`, `/usr/lib/jvm/*`, Android Studio JBR paths).
  - [x] `findTool(_ name: String)`: search `PATH` (prepending `/opt/homebrew/bin` on macOS only; `/usr/local/bin` and `~/.local/bin` on both) for `android`, `git`, `nohup`, `ssh`, `rsync`.
  - [x] `executablePath`: `Bundle.main.executablePath` on macOS, `/proc/self/exe` (falling back to `CommandLine.arguments[0]`) on Linux — remove force unwrap in `Machine.swift:141`.
  - [x] `compileJavaURL()`: search `.app/Contents/Resources/Compile.java`, `<exe-dir>/Compile.java`, `<exe-dir>/../share/mistara/Compile.java`, and repo root / `Resources/Compile.java`.
  - [x] `moveOrCopy(from:to:)`: safe cross-filesystem move (falls back to copy + remove on `EXDEV` when `/tmp` is `tmpfs` on Linux).
  - [x] `sendUnixSocket(path:payload:wait:)`: Darwin uses `SO_NOSIGPIPE`; Linux uses `Int32(SOCK_STREAM.rawValue)` (on Glibc) and `MSG_NOSIGNAL` / `signal(SIGPIPE, SIG_IGN)` (since `SO_NOSIGPIPE` does not exist on Linux).
- [x] **Update `Renderer.swift`**:
  - [x] Use `Platform.defaultLockFile` (creating parent dir), `Platform.findTool("android")`, `Platform.findJavaHome()`, `Platform.defaultAndroidHome`, and `Platform.moveOrCopy(from:to:)` in `keep(...)`.
  - [x] Replace macOS-only error strings ("This Mac", `brew install --cask android-cli`) with OS-appropriate instructions (official `dl.google.com/android/cli/latest/linux_{x86_64,arm64}/install.sh` on Linux).
- [x] **Update `Quick.swift`**:
  - [x] Use `Platform` for `realpath`/`free`, `chmod`, `usleep`, `findJavaHome(minVersion: 17)`, `findTool("nohup")`, `compileJavaURL()`, and `sendUnixSocket(...)`.
  - [x] Replace all `(x as NSString)` path calls (`Quick.swift:194,231,243,304`) with `URL(fileURLWithPath:)` or pure-Swift path helpers.
- [x] **Update `Machine.swift`**:
  - [x] Replace `fts_open`/`fts_read`/`fts_close`/`fts_set` + `st_mtimespec` (`Machine.swift:15-36`) with a portable POSIX `opendir`/`readdir`/`lstat` walker (handles root symlink, skips `.`-dirs/`build`/`node_modules`/test source sets, uses `st_mtimespec` on Darwin / `st_mtim` on Linux).
  - [x] Replace `memmem` (`Machine.swift:79`) with `Data.range(of: Data(s.utf8))` (or portable byte scan).
  - [x] Replace `(x as NSString)` (`Machine.swift:55,126`), `Bundle.main.executablePath!`, hardcoded `/usr/bin/ssh` & `/usr/bin/rsync`, and `~/Library/Caches/Mistara` with `Platform` helpers.
  - [x] Guard `UserDefaults.standard` reads cleanly on Linux (optionally support `MISTARA_REPO` / `MISTARA_HOST` / `MISTARA_HOST_APP` env vars).

## Phase 2 — Portable Image Decoding, ObjC Removal & Core/CLI Split

- [x] **Remove ObjC-bridging dependencies in `Measure.swift` & `Review.swift`**:
  - [x] `Measure.swift:41,78,135`: replace `meaning: NSDictionary` (`sem as NSDictionary`) with a pure-Swift `Equatable` semantics value type so `isSame(_:)` compiles and matches macOS behavior on Linux.
  - [x] `Review.swift:209`: replace `NSOrderedSet(array: v).array as! [String]` with pure-Swift order-preserving deduplication.
  - [x] `Review.swift:153,155`: replace `(x as NSString).lastPathComponent` with `URL(fileURLWithPath:).lastPathComponent`.
  - [x] `Review.swift:102`: use `Platform.findTool("git")` instead of hardcoded `/usr/bin/git`.
  - [x] `Review.swift:299`: import `Platform`/`Glibc` so `pow()` compiles on Linux.
  - [x] Verify `localizedStandardCompare` (`Measure.swift:440`) and `compare(_:options:.numeric)` (`Quick.swift:89,302`) on Linux `swift-foundation` (replace with a tiny pure-Swift numeric comparator if needed).
- [x] **Decouple geometry & concurrency in `Measure.swift`**:
  - [x] Define pure-Swift `Size` (`width: Double, height: Double`) and `Box.midX`/`Box.midY`, `Box.has(x:y:)`, `Frame.at(x:y:)`.
  - [x] Keep `#if canImport(CoreGraphics)` convenience extensions (`Box.rect`, `Frame.at(_ p: CGPoint)`) so `Look.swift` and `Sheet.swift` need minimal edits.
  - [x] Replace `DispatchQueue.concurrentPerform` (`Measure.swift:444`) with a portable parallel/sequential loader tested on Linux.
- [x] **Implement portable `Bitmap` (`Bitmap.swift`)**:
  - [x] Add `Sources/CStbImage/` vendoring single-header `stb_image.h` (public domain / MIT) with a minimal C wrapper.
  - [x] macOS path: load & crop via `ImageIO`/`CoreGraphics` (preserving `cgImage: CGImage` for SwiftUI `Image(decorative:scale:)` in `Look.swift` & `Sheet.swift`), extract premultiplied RGBA bytes on demand.
  - [x] Linux path: decode PNG via `stbi_load(..., 4)`, crop via row-copy when JSON dimensions are smaller, and **premultiply RGB by alpha** so `Pixels.differs(from:)` and `Pixels.faint()` match macOS byte-for-byte.
- [x] **Update `Frame` (`Measure.swift`) and `Pixels` (`Review.swift`)** to use `Bitmap` and remove `import AppKit` / `import SwiftUI` from both files.
- [x] **Gate `--sheet` & extract CLI entry point**:
  - [x] Gate `SheetPicture.save` in `Review.swift:154-157` behind `#if canImport(SwiftUI)`; on Linux, print `--sheet is not supported on Linux yet.` and exit `2`.
  - [x] Create `Sources/MistaraCLI/Main.swift` (`@main` `static func main() async`, line-buffering `stdout` via `setvbuf` and dispatching `Command.all`).
  - [ ] Keep `Sources/MistaraApp/Mistara.swift`, `Look.swift`, `Sheet.swift` building on macOS against `MistaraCore`.

## Phase 3 — Swift Package Manager, Portable Tests & Linux Verification

- [x] **Create `Package.swift`** (`// swift-tools-version: 6.0`, `.swiftLanguageMode(.v5)`):
  - [x] `CStbImage` C target (used on Linux).
  - [x] `MistaraCore` library target (`Sources/MistaraCore`).
  - [x] `mistara` executable target (`Sources/MistaraCLI`).
  - [x] `#if os(macOS)` `Mistara` app executable target (`Sources/MistaraApp`).
- [x] **Update `build.sh` (macOS)**:
  - [x] Build `Mistara` via `swift build -c release --product Mistara` (or `swiftc` with new `Sources/` layout) and assemble `Mistara.app` with versioned `Info.plist`, `Compile.java`, `Mistara.icns`, and `codesign`.
  - [ ] Verify GUI launch, `--shot`, `--sheet`, `--version`, and `Info.plist`/icon check.
- [x] **Port `test.sh` to portable `bash` (`#!/usr/bin/env bash`)**:
  - [x] Replace zsh-only features (`print -r`, `${0:A:h}`, `${var:t}`, `*(N)` globs, macOS `sed -i ""`) with portable `bash` + POSIX commands (`printf`, `dirname`/`cd -P`, `basename`, temp file or portable `sed`).
  - [x] Accept `MISTARA_BIN` (auto-detecting `Mistara.app/Contents/MacOS/Mistara` on macOS and `.build/release/mistara` on Linux).
  - [x] Gate `plutil` / `Mistara.icns` check behind `[[ $(uname -s) == Darwin ]]`.
  - [x] Add test assertions for `--sheet` exit code `2` on Linux and `Compile.java` discovery.
- [ ] **Verify on Linux (`x86_64` and `arm64`)** (`x86_64` verified; `arm64` pending CI/hardware):
  - [x] `swift build -c release --product mistara` compiles cleanly.
  - [x] Full `./test.sh` fixture suite passes on Linux (including pixel contrast, emoji, diffing, Kotlin parser, settings validation, options planning, exit codes).
  - [ ] Evaluate **Swift Static Linux SDK (`musl`)** vs **`ubuntu-22.04` + `--static-swift-stdlib`** for maximum Linux distro portability.
  - [x] Smoke-test end-to-end `mistara review` (including fast renders with `Compile.java` and `--font 1,2` temp-to-cache move) on Linux with Google's `android` CLI, Android SDK, and JDK 17+.

## Phase 4 — Multi-Platform CI & Release Workflow

- [x] **Update `.github/workflows/test.yml`**:
  - [x] Keep `test-macos` on `macos-26` (with `!github.event.repository.private` cost guard).
  - [x] Add `test-linux` on `ubuntu-24.04` (Swift 6.x toolchain or `swift:6.x` container) running `swift build -c release` and `./test.sh`.
- [x] **Create `.github/workflows/release.yml`**:
  - [x] Triggers: `push.tags: ["v*"]` and `workflow_dispatch` (`version`, `dry_run` boolean defaulting to `true`).
  - [x] Concurrency: `release-${{ github.ref }}`, `cancel-in-progress: false`.
  - [x] Permissions: `contents: read` at workflow level; `contents: write` on `publish` job only.
  - [x] Job `verify-version`: validate semver tag format, check tag matches `Version.swift`/`VERSION`, output `version` and `is_prerelease`.
  - [x] Job `build-macos` (`macos-26`): `./build.sh`, `./test.sh`, verify `--version`, package `Mistara.app` with `ditto -c -k --keepParent` → `mistara-<ver>-macos-arm64.zip`, unzip & smoke-test the packaged archive, upload artifact.
  - [x] Job `build-linux` (matrix `x86_64` on `ubuntu-24.04` + `arm64` on `ubuntu-24.04-arm`, or Static Linux SDK): build release binary, run `./test.sh`, package `mistara` + `Compile.java` + `LICENSE` + `README.md` → `mistara-<ver>-linux-<arch>.tar.gz`, extract & smoke-test the packaged tarball, upload artifact.
  - [x] Job `publish` (`needs: [verify-version, build-macos, build-linux]`): skip on `dry_run`, download all artifacts to `dist/`, generate `dist/SHA256SUMS.txt`, extract `## <ver>` notes from `CHANGELOG.md` (fallback to auto-generated notes), and publish via `softprops/action-gh-release@v2` (marking prerelease when tag contains `-`).
- [ ] **Dry-run the release workflow** via `workflow_dispatch` and inspect all produced archives and checksums.
- [ ] **Optional hardening (follow-up)**:
  - [ ] Add GitHub artifact provenance attestations (`actions/attest-build-provenance`).
  - [ ] Add macOS Developer ID signing & notarization via GitHub Secrets.
  - [ ] Add macOS `x86_64` build if Intel Mac support is requested.

## Phase 5 — Documentation & First Multi-Platform Release

- [x] **Update `README.md`**:
  - [x] Document Linux prerequisites (`android` CLI install commands for `x86_64`/`arm64`, Android SDK, JDK 17+).
  - [x] Add download & install instructions from GitHub Releases (macOS `.zip` + Linux `.tar.gz` + `SHA256SUMS.txt` verification).
  - [x] Clearly document Linux scope (CLI-only; GUI is macOS-only; `--sheet` status).
- [x] **Update `CHANGELOG.md`** with Linux CLI support and multi-platform release artifacts.
- [ ] **Tag and verify first multi-platform release** (e.g., `v0.2.0-alpha` or `v0.2.0`):
  - [ ] Confirm GitHub Release contains `mistara-<ver>-macos-arm64.zip`, `mistara-<ver>-linux-x86_64.tar.gz`, `mistara-<ver>-linux-arm64.tar.gz`, and `SHA256SUMS.txt`.
  - [ ] Download, verify checksums, and run `mistara --version` and `mistara check` from each archive.
