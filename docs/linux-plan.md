# Plan: Linux Support & Multi-Platform Release Workflow

## Goal

1. Run **Mistara CLI** (`list`, `check`, `review`, `render`, `trees`, `newest`, `plan`, `classes`, `cleared`, `help`, `--version`) natively on **Linux** (`x86_64` and `arm64`) without macOS, AppKit, or SwiftUI.
2. Keep the macOS GUI (`Mistara.app`) working unchanged while sharing all core logic in a single Swift Package Manager codebase.
3. Add a **GitHub Actions release workflow** (`.github/workflows/release.yml`) that builds, verifies, packages, checksums, and publishes release artifacts for **all supported platforms** when a version tag (`v*`) is pushed.

---

## Codebase Audit (Line-by-Line Review)

Total source size: ~3,000 lines across 11 Swift files + `Compile.java`, currently built with `build.sh` (`swiftc -swift-version 5` on macOS only).

| File | Lines | Current Imports | Role | Linux Blockers Found |
|---|---|---|---|---|
| `Kotlin.swift` | 96 | `Foundation` | Kotlin source parser & preview discovery | Ready (pure Foundation + `NSRegularExpression`) |
| `Settings.swift` | 89 | `Foundation` | `mistara.json` loader & validator | Ready (uses `URL.appending(path:)` → needs Swift 6.0+ Foundation) |
| `Options.swift` | 358 | `Foundation` | Variant planning, device specs, window size classes | Ready (pure Foundation) |
| `Machine.swift` | 187 | `Foundation` | File walker, source scanner, cache paths, SSH, `Process` | `fts_open`/`fts_read` + `st_mtimespec` (Darwin-only), `memmem`, `(s as NSString)`, `~/Library/Caches/Mistara`, `Bundle.main.executablePath!`, hardcoded `/usr/bin/ssh` & `/usr/bin/rsync`, `UserDefaults` |
| `Quick.swift` | 363 | `Foundation` | Warm Kotlin compiler client (`Compile.java`) | `Darwin.socket`, `SOCK_STREAM` type (`__socket_type` on Glibc), `SO_NOSIGPIPE` (missing on Linux), `realpath`/`free`/`chmod`/`usleep` (need `Glibc`), `(s as NSString)`, `Bundle.main.url(forResource: "Compile")`, `/usr/libexec/java_home`, Android Studio macOS JBR path, `/usr/bin/nohup` |
| `Renderer.swift` | 218 | `Foundation` | Calls `android preview`, lock file, env setup | `Darwin.open`/`flock` (needs `Glibc` + parent dir creation), `~/Library/Caches/Mistara.lock`, `~/Library/Android/sdk`, `/usr/libexec/java_home`, `/opt/homebrew/bin`, macOS-only error messages, **`moveItem` across `/tmp` (`tmpfs`) → `~/.cache` (`EXDEV` risk)** |
| `Measure.swift` | 461 | `AppKit`, `SwiftUI` | Tree model, spacing/touch/text/TalkBack checks, `Frame` | `CGImage`/`CGImageSourceCreateWithURL`, `CGPoint`/`CGSize`/`CGRect`, **`sem as NSDictionary`** (no ObjC bridging on Linux), `DispatchQueue.concurrentPerform`, `localizedStandardCompare` verification |
| `Review.swift` | 346 | `AppKit`, `Foundation` | CLI commands, report formatting, diffing, `Pixels` contrast | `CGImage`/`CGContext` pixel decoding, **`Bundle.main.infoDictionary` for `--version`** (returns `"?"` on Linux), **`NSOrderedSet`**, `(s as NSString)`, `pow()` (needs `Glibc`), `/usr/bin/git`, `SheetPicture.save` (SwiftUI) |
| `Mistara.swift` | 274 | `AppKit`, `SwiftUI` | macOS GUI (`Desk`, `Delegate`) + `@main` CLI dispatch | macOS-only; extract `@main` CLI entry point (also needs `Glibc` for `setvbuf`) |
| `Look.swift` | 289 | `AppKit`, `Combine`, `SwiftUI` | macOS window UI & rulers | macOS-only (`frame.image: CGImage`, `box.rect`, `frame.at(CGPoint)`) |
| `Sheet.swift` | 179 | `AppKit`, `SwiftUI` | macOS sheet view, `OptionsPanel`, `SheetPicture.save` | macOS-only (Linux `--sheet` exits 2 with clear unsupported message in Phase 1) |
| `Compile.java` | 143 | JDK 17+ stdlib | Warm Kotlin compiler daemon (Unix domain socket) | Ready (JVM 17+, cross-platform; `///` comments are valid single-line comments in Java) |

---

## Detailed Design

### 1. Swift Toolchain & Language Mode
- The codebase already uses **Swift 6.0+ APIs** (`Sequence.count(where:)`, `URL.appending(path:)`, `nonisolated(unsafe)`, `if` expressions) while compiling with `-swift-version 5` (Swift 5 language mode, avoiding strict concurrency errors on `Node` and `Frame`).
- Therefore:
  - Require **Swift 6.0+** toolchain on both macOS and Linux (`// swift-tools-version: 6.0`).
  - Set `.swiftLanguageMode(.v5)` in `Package.swift` so existing code compiles with zero unrelated concurrency churn.

### 2. Repository & SwiftPM Target Layout

Keep `Compile.java` and `Mistara.icns` accessible while organizing Swift sources cleanly for SwiftPM:

```text
Package.swift
VERSION                       # Single source of truth (e.g., 0.2.0) — or Sources/MistaraCore/Version.swift
Sources/
  CStbImage/                  # Vendored single-header stb_image.h + tiny C wrapper (used on Linux)
    include/stb_image_shim.h
    stb_image_shim.c
  MistaraCore/                # Cross-platform library (Foundation + C/OS shims only)
    Version.swift
    Platform.swift            # Darwin/Glibc shims, paths, tool & JDK discovery, safe file move
    Bitmap.swift              # Portable RGBA image loader (ImageIO on macOS, CStbImage on Linux)
    Kotlin.swift
    Settings.swift
    Options.swift
    Quick.swift
    Renderer.swift
    Machine.swift
    Measure.swift
    Review.swift
  MistaraCLI/                 # Cross-platform CLI executable (`mistara`)
    Main.swift                # @main async CLI entry point
  MistaraApp/                 # macOS-only GUI + CLI app executable (`Mistara`)
    Mistara.swift
    Look.swift
    Sheet.swift
Resources/
  Compile.java                # (or keep at repo root and reference/copy during packaging)
  Mistara.icns
```

- **macOS `build.sh`**: builds the `Mistara` product via `swift build -c release --product Mistara` (or compiles `MistaraCore` + `MistaraApp`), then packages `Mistara.app` with `Info.plist` (version read from `Version.swift`/`VERSION`), `Compile.java`, `Mistara.icns`, and `codesign`.
- **Linux build**: `swift build -c release --product mistara`.
- **macOS GUI zero-churn shims**: keep `#if canImport(CoreGraphics)` extensions on `Box` (`var rect: CGRect`) and `Frame` (`let cgImage: CGImage`, `func at(_ p: CGPoint) -> Node?`) so `Look.swift` and `Sheet.swift` require almost no edits.

### 3. Linux Compatibility Fixes (Core)

1. **System & C library shims (`Platform.swift`)**:
   - `#if canImport(Darwin) import Darwin #elseif canImport(Glibc) import Glibc #elseif canImport(Musl) import Musl #endif`.
   - Wrap `open`, `close`, `flock`, `chmod`, `realpath`, `usleep`, `pow`, `setvbuf`.
   - **Unix domain sockets (`Quick.swift:344-362`)**:
     - On Darwin: `Darwin.socket(AF_UNIX, SOCK_STREAM, 0)` + `SO_NOSIGPIPE`.
     - On Linux: `socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)` (on Glibc; `SOCK_STREAM` on Musl) — **`SO_NOSIGPIPE` does not exist on Linux**. Ignore `SIGPIPE` (`signal(SIGPIPE, SIG_IGN)`) or write via POSIX `send(..., Int32(MSG_NOSIGNAL))` and read via `recv`/`read` directly on the fd.
2. **Portable directory walker & byte search (`Machine.swift:15-36, 79`)**:
   - Replace `fts_open`/`fts_read`/`fts_close`/`fts_set` + `s.st_mtimespec` (Linux uses `st_mtim` and `<fts.h>` differs across glibc/musl/LFS) with a compact recursive POSIX `opendir`/`readdir`/`lstat` walker (still 10x faster than `FileManager`, handles root symlink via `stat` on root and `lstat` on children, skips hidden dirs, `build`, `node_modules`, and test source sets identically).
   - Replace `memmem` with `Data.range(of: Data(s.utf8))` (or a small pure-Swift byte search).
3. **Eliminate ObjC/Foundation-bridging idioms that fail on Linux**:
   - `Measure.swift:41,78,135`: replace `meaning: NSDictionary` (`sem as NSDictionary`) with a pure-Swift recursive `enum SemanticsValue: Equatable` (or canonical JSON/string map) so `kid.meaning == meaning` works identically on Linux.
   - `Review.swift:209`: replace `NSOrderedSet(array: v).array as! [String]` with a 2-line pure-Swift order-preserving deduplication.
   - Replace all `(path as NSString).lastPathComponent` and `.deletingLastPathComponent` (`Machine.swift:55,126`, `Quick.swift:194,231,243,304`, `Review.swift:153,155`) with `URL(fileURLWithPath:)` or pure-Swift path helpers.
   - Verify `String.localizedStandardCompare` (`Measure.swift:440`) and `String.compare(_:options:.numeric)` (`Quick.swift:89,302`) on Linux `swift-foundation`; replace with a tiny pure-Swift numeric comparator if behavior diverges.
4. **Paths, tools, JDK, and Android SDK (`Platform.swift`, `Renderer.swift`, `Quick.swift`, `Machine.swift`)**:
   - **Cache dir**: `MISTARA_CACHE` → on macOS `~/Library/Caches/Mistara`; on Linux `$XDG_CACHE_HOME/mistara` or `~/.cache/mistara`.
   - **Lock file**: ensure parent directory exists before `open()`. macOS: `~/Library/Caches/Mistara.lock` (preserves compatibility with existing macOS builds); Linux: `<cache>/mistara.lock`.
   - **Temp-to-cache file move (`Renderer.swift:88,105-107`)**: on Linux `/tmp` is often `tmpfs` while `~/.cache` is on disk, so `moveItem` can fail with `EXDEV` (cross-device link). Add a `Platform.moveOrCopy(from:to:)` helper (falls back to copy + remove on error) or stage `work` inside `Machine.cache`.
   - **`android` CLI discovery**: search `PATH` (prepending `/opt/homebrew/bin` only on macOS; `/usr/local/bin` and `~/.local/bin` on both). On Linux, error messages should show the official install command:
     - `x86_64`: `curl -fsSL https://dl.google.com/android/cli/latest/linux_x86_64/install.sh | bash`
     - `arm64`: `curl -fsSL https://dl.google.com/android/cli/latest/linux_arm64/install.sh | bash`
   - **Android SDK**: `ANDROID_HOME` → `ANDROID_SDK_ROOT` → macOS `~/Library/Android/sdk` / Linux `~/Android/Sdk`.
   - **JDK 17+ discovery** (both `Renderer.swift` and `Quick.swift`):
     1. `JAVA_HOME` (verify `$JAVA_HOME/bin/java` exists and version >= 17 for `Quick`).
     2. macOS: `/usr/libexec/java_home -v 17+`, then `/Applications/Android Studio.app/Contents/jbr/Contents/Home`.
     3. Linux: `java` in `PATH` (resolve symlink via `realpath` to find `JAVA_HOME`), then scan `/usr/lib/jvm/*` and common Android Studio JBR paths (`~/android-studio/jbr`, `/opt/android-studio/jbr`, `~/.local/share/JetBrains/Toolbox/...`).
   - **`Compile.java` lookup (`Quick.swift:295`)**: search in order:
     1. `Bundle.main.url(forResource: "Compile", withExtension: "java")` (macOS `.app`)
     2. Same directory as executable (`<exe-dir>/Compile.java`)
     3. `<exe-dir>/../share/mistara/Compile.java` (installed Linux prefix)
     4. Repo root / `Resources/Compile.java` (local dev runs via `swift run`)
   - **External commands**: resolve `git`, `nohup`, `ssh`, `rsync` via `Platform.findTool(_:)` instead of hardcoded `/usr/bin/...`; replace `Bundle.main.executablePath!` with safe `Platform.executablePath` (`/proc/self/exe` on Linux, `Bundle.main.executablePath` on macOS).
   - **Version string (`Review.swift:7`)**: single source of truth `Version.current` in Swift (validated against `Info.plist` on macOS and release tag in CI) instead of reading `Bundle.main.infoDictionary` only.
5. **Portable image decoding & pixel parity (`Bitmap.swift`, `Measure.swift`, `Review.swift`)**:
   - `Bitmap` stores `width: Int`, `height: Int`, `rgba: [UInt8]` (premultiplied RGBA, matching macOS `CGImageAlphaInfo.premultipliedLast`) plus optional `#if canImport(CoreGraphics) let cgImage: CGImage #endif` for macOS GUI rendering.
   - **macOS**: decode & crop via `ImageIO` (`CGImageSourceCreateWithURL`) and render RGBA via `CGContext` on demand.
   - **Linux**: decode PNG to 4-channel RGBA via vendored single-header `stb_image.h` (`stbi_load(..., 4)`), crop by row-copy when JSON `width`/`height` < image dimensions, and premultiply RGB by alpha (`r = (r * a + 127) / 255`) so `Pixels.differs(from:)` and `Pixels.faint()` produce identical results on macOS and Linux.
   - **Concurrency (`Measure.swift:444`)**: replace `DispatchQueue.concurrentPerform` with a portable parallel helper (or `DispatchQueue.concurrentPerform` under `#if canImport(Darwin)` and Swift concurrency / sequential loop on Linux — PNG loading is fast enough that sequential or bounded `TaskGroup` is simple and race-free).
6. **Sheet rendering (`--sheet`)**:
   - Gate `SheetPicture.save` behind `#if canImport(SwiftUI)`.
   - On Linux Phase 1, passing `--sheet` exits with code `2` and prints a clear message: `--sheet is not supported on Linux yet.` (Software sheet compositing can be added in a later phase if needed.)
7. **Portable test suite (`test.sh`)**:
   - Rewrite `test.sh` in portable `bash` (`#!/usr/bin/env bash`), eliminating zsh-only constructs (`print -r`, `${0:A:h}`, `${var:t}`, `*(N)` globs, macOS-only `sed -i ""`).
   - Accept binary path via env/arg (`MISTARA_BIN=...`), defaulting to `Mistara.app/Contents/MacOS/Mistara` on macOS and `.build/release/mistara` on Linux.
   - Gate the `Info.plist`/`Mistara.icns` (`plutil`) assertion to `Darwin` only; run every other fixture test (`list`, `check`, `cleared`, `plan`, `classes`, `review` error paths, `--version`) on both macOS and Linux.
   - Add a dedicated test verifying `Compile.java` discovery and cross-device/non-macOS cache path behavior on Linux.

---

## Target Platform Matrix

| Platform | Arch | Archive Name | Contents | GitHub Runner |
|---|---|---|---|---|
| **macOS** | `arm64` (Apple Silicon) | `mistara-<ver>-macos-arm64.zip` | `Mistara.app` (GUI + CLI + `Compile.java` + `Mistara.icns`) | `macos-26` (matches `test.yml`) |
| **Linux** | `x86_64` | `mistara-<ver>-linux-x86_64.tar.gz` | `mistara` binary + `Compile.java` + `LICENSE` + `README.md` | `ubuntu-24.04` (or `ubuntu-22.04` / Static Linux SDK) |
| **Linux** | `arm64` | `mistara-<ver>-linux-arm64.tar.gz` | `mistara` binary + `Compile.java` + `LICENSE` + `README.md` | `ubuntu-24.04-arm` (or cross-compile via Static Linux SDK) |

> [!NOTE]
> Every release also publishes `SHA256SUMS.txt` covering all archives.
> macOS `x86_64` (Intel) is intentionally omitted unless requested (the README specifies Apple Silicon only).

### Linux Binary Portability Strategy

A dynamically linked binary built on `ubuntu-24.04` (glibc 2.39) will fail to run on Ubuntu 22.04 (glibc 2.35), Debian 12 (glibc 2.36), or older enterprise distros. Choose between two approaches during Phase 3/4:

1. **Preferred — Swift Static Linux SDK (`musl`)**:
   - Build fully static binaries (`--swift-sdk x86_64-swift-linux-musl` and `aarch64-swift-linux-musl`) on a single `ubuntu-24.04` runner (can even cross-compile `arm64` cleanly, or verify natively on `ubuntu-24.04-arm`).
   - Runs on virtually any Linux distro (Ubuntu, Debian, Fedora, Arch, Alpine, NixOS) with zero glibc or Swift runtime dependencies.
   - Verify `Foundation` (`NSRegularExpression`/ICU) and `CStbImage` link cleanly with the Static Linux SDK.
2. **Fallback — `ubuntu-22.04` + `--static-swift-stdlib`** (or official `swift:6.1-jammy` Docker container):
   - Links Swift stdlib statically while targeting older glibc 2.35, working across Ubuntu 22.04+, Debian 12+, Fedora, and Arch without musl caveats.

---

## CI & Release Workflow Design

### 1. Continuous Integration (`.github/workflows/test.yml`)
- Run on `pull_request` and `push` to `main`.
- Two parallel jobs:
  - `test-macos` (`runs-on: macos-26`, keeping `if: ${{ !github.event.repository.private }}`): runs `./build.sh` and `./test.sh`.
  - `test-linux` (`runs-on: ubuntu-24.04`): installs Swift 6.x (or uses `container: swift:6.1-noble`), runs `swift build -c release` and `./test.sh`.

### 2. Multi-Platform Release (`.github/workflows/release.yml`)

#### Triggers & Concurrency
- `push.tags: ["v*"]` (strictly validate `^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$`).
- `workflow_dispatch` with inputs:
  - `version` (optional string for dry-run archive naming, default from `VERSION`)
  - `dry_run` (boolean, default `true` on manual dispatch)
- `concurrency`: `group: release-${{ github.ref }}`, `cancel-in-progress: false`.

#### Permissions
- Top-level: `permissions: contents: read`.
- `publish` job only: `permissions: contents: write` (add `id-token: write` and `attestations: write` if enabling artifact provenance attestations).

#### Job Graph

```mermaid
flowchart LR
    V["verify-version"] --> M["build-macos (arm64)"]
    V --> LX["build-linux (x86_64)"]
    V --> LA["build-linux (arm64)"]
    M --> P["publish (SHA256SUMS + GitHub Release)"]
    LX --> P
    LA --> P
```

#### Job Responsibilities
1. **`verify-version`** (`ubuntu-24.04`):
   - Extracts version `VER` from tag (`v0.2.0` → `0.2.0`) or `inputs.version`.
   - Verifies `VER` matches the version declared in `Sources/MistaraCore/Version.swift` (and `build.sh` / `VERSION`), failing fast before burning macOS runner minutes on a mismatched tag.
   - Outputs `version` and `is_prerelease` (`true` if `VER` contains `-`).
2. **`build-macos`** (`macos-26`):
   - Runs `./build.sh` and `./test.sh`.
   - Verifies `./Mistara.app/Contents/MacOS/Mistara --version` equals `"Mistara ${VER}"`.
   - Packages with `ditto -c -k --keepParent Mistara.app mistara-${VER}-macos-arm64.zip` (preserves bundle structure, symlinks, and executable bits).
   - Smoke-tests by unzipping into a temp dir and running `Mistara.app/Contents/MacOS/Mistara --version` and `check test/pictures`.
   - Uploads artifact.
3. **`build-linux`** (matrix: `x86_64` on `ubuntu-24.04`, `arm64` on `ubuntu-24.04-arm`):
   - Installs Swift 6.x (or runs in `swift:6.x` container / Static Linux SDK).
   - Builds `mistara` in release mode and runs `./test.sh`.
   - Stages `mistara-${VER}-linux-${ARCH}/` containing `mistara`, `Compile.java`, `LICENSE`, `README.md` (with `chmod +x mistara`) and creates `mistara-${VER}-linux-${ARCH}.tar.gz`.
   - Smoke-tests by extracting the tarball into a clean temp dir and running `./mistara --version` and `./mistara check test/pictures`.
   - Uploads artifact.
4. **`publish`** (`ubuntu-24.04`, `needs: [verify-version, build-macos, build-linux]`):
   - Skips creating a GitHub Release when `dry_run == true` (artifacts remain downloadable from the workflow run for inspection).
   - Downloads all archives into `dist/`.
   - Generates `dist/SHA256SUMS.txt` (`(cd dist && sha256sum mistara-* > SHA256SUMS.txt)`).
   - Extracts matching section `## ${VER}` from `CHANGELOG.md` (falling back to GitHub auto-generated release notes if missing).
   - Publishes GitHub Release via `softprops/action-gh-release@v2` with `prerelease: ${{ needs.verify-version.outputs.is_prerelease == 'true' }}`.

---

## Risks & Open Decisions

1. **Linux PNG decoder**:
   - **Recommended**: Vendor single-header `stb_image.h` (public domain / MIT) in `Sources/CStbImage` — zero runtime `.so` dependencies, works with both glibc and musl static builds, handles all PNG bit depths/color types cleanly.
   - Alternative: system `libpng` (adds `apt install libpng-dev` / runtime `.so` coupling).
2. **Linux binary linking (musl Static SDK vs `ubuntu-22.04` glibc)**:
   - Test Swift Static Linux SDK (`musl`) first in Phase 3; fall back to `ubuntu-22.04` + `--static-swift-stdlib` if `NSRegularExpression`/ICU or `Process` hits any musl snag.
3. **macOS Gatekeeper / notarization**:
   - Ad-hoc signing (`codesign -s - -f`) works for alpha releases (users run `xattr -cr Mistara.app` or right-click → Open). Adding Apple Developer ID signing + `notarytool` via GitHub Secrets is tracked as optional hardening.
4. **Linux `--sheet` & Linux GUI**:
   - Out of scope for Phase 1. Linux ships as a full-featured CLI (for developers, CI, and coding agents); GUI remains macOS-only.
5. **macOS Intel (`x86_64`)**:
   - Omitted unless explicitly requested.
