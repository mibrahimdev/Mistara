# Plan: Linux Support & Multi-Platform Release Workflow

## Goal

1. Run **Mistara CLI** (`list`, `check`, `review`, `plan`, `classes`, `cleared`, `help`, `--version`) natively on **Linux** (`x86_64` and `arm64`) without macOS, AppKit, or SwiftUI.
2. Provide a clean path to keep macOS GUI (`Mistara.app`) working unchanged while sharing all core logic in a single codebase.
3. Add a **GitHub Actions release workflow** that builds, tests, packages, checksums, and publishes release artifacts for **all supported platforms** when a version tag (`v*`) is pushed.

---

## Current State (Codebase Audit)

Total source size: ~3,000 lines across 11 Swift files + `Compile.java`, built with `build.sh` (`swiftc` directly, macOS-only `zsh`).

| File | Lines | Current Imports | Role | Linux Status |
|---|---|---|---|---|
| `Kotlin.swift` | 96 | `Foundation` | Kotlin source parser & preview discovery | Ready (pure Foundation) |
| `Settings.swift` | 89 | `Foundation` | `mistara.json` loader & validator | Ready (pure Foundation) |
| `Options.swift` | 358 | `Foundation` | Variant planning, device specs, window size classes | Ready (pure Foundation) |
| `Quick.swift` | 363 | `Foundation` | Fast incremental Kotlin compile daemon (`Compile.java`) | Needs small shims (`Darwin.socket`, JDK lookup) |
| `Renderer.swift` | 218 | `Foundation` | Calls `android preview`, file lock, env setup | Needs shims (`Darwin.open`/lock, `ANDROID_HOME`, `JAVA_HOME`, cache/lock path) |
| `Machine.swift` | 187 | `Foundation` | Cache paths, SSH remote host, `Process` runner | Needs shims (XDG cache path, `UserDefaults` guard, `rsync`/`ssh` paths) |
| `Measure.swift` | 461 | `AppKit`, `SwiftUI` | Tree model, spacing/touch/text/TalkBack checks, `Frame` | Split: decouple `Frame` image loading (`CGImageSource`) & geometry (`CGPoint`/`CGSize`/`CGRect`) & `DispatchQueue.concurrentPerform` |
| `Review.swift` | 346 | `AppKit`, `Foundation` | CLI commands, report formatting, diffing, `Pixels` contrast | Split: replace `CGImage`/`CGContext` pixel decoding with portable PNG decoder |
| `Mistara.swift` | 274 | `AppKit`, `SwiftUI` | macOS GUI (`Desk`, `Delegate`) + `@main` CLI dispatch | Keep macOS-only; extract `@main` CLI entry point |
| `Look.swift` | 289 | `AppKit`, `Combine`, `SwiftUI` | macOS window UI & rulers | macOS-only |
| `Sheet.swift` | 179 | `AppKit`, `SwiftUI` | macOS sheet view, `OptionsPanel`, `SheetPicture.save` | macOS-only (Linux `--sheet` needs fallback or explicit unsupported message initially) |
| `Compile.java` | 143 | JDK stdlib | Warm Kotlin compiler daemon | Ready (JVM, cross-platform) |

### Key macOS-Only Dependencies Found

1. **System modules**: `Darwin.open` (`Renderer.swift:162`), `Darwin.socket` (`Quick.swift:350`) — need `#if canImport(Darwin) import Darwin #else import Glibc #endif`.
2. **Default paths**:
   - Cache: `~/Library/Caches/Mistara` (`Machine.swift:117`) → Linux: `$XDG_CACHE_HOME/mistara` or `~/.cache/mistara` (overridable by `MISTARA_CACHE`).
   - Lock file: `~/Library/Caches/Mistara.lock` (`Renderer.swift:162`) → derive from `Machine.cache`.
   - Android SDK: `~/Library/Android/sdk` (`Renderer.swift:193`) → Linux: `$ANDROID_HOME`, `$ANDROID_SDK_ROOT`, or `~/Android/Sdk`.
   - Java lookup: `/usr/libexec/java_home` & `/Applications/Android Studio.app/...` (`Quick.swift:323-325`, `Renderer.swift:186-191`) → Linux: `$JAVA_HOME`, `which java`, common paths (`/usr/lib/jvm/...`, Android Studio JBR).
   - SSH/rsync paths & control socket (`Machine.swift:121,137-138,153-154`): use XDG cache dir / `/usr/bin/env ssh` & `rsync`.
   - `PATH` prepends `/opt/homebrew/bin` (`Renderer.swift:181`): keep macOS-specific prefix under `#if os(macOS)`.
3. **Image decoding & geometry**:
   - `Measure.swift`: `CGImage`, `CGImageSourceCreateWithURL`, `CGSize`, `CGPoint`, `CGRect`, `DispatchQueue.concurrentPerform`.
   - `Review.swift`: `Pixels.init(_: CGImage)` using `CGContext` + `CGColorSpace` to produce RGBA `[UInt8]`.
   - Replace with a lightweight platform-agnostic `Bitmap` (`width`, `height`, `rgba: [UInt8]`) and `Point`/`Size`/`Rect` (or `CoreFoundation`/`Foundation` equivalents). On macOS, `ImageIO`/`CoreGraphics` can back it; on Linux, use a small pure-Swift PNG decoder or C library (`libpng` / `stb_image` vendored as a single header target in SwiftPM).
4. **Sheet rendering (`--sheet`)**:
   - Currently uses SwiftUI `ImageRenderer` + `NSBitmapImageRep` (`Sheet.swift:124-131`).
   - Phase 1 (Linux CLI): return exit code 2 with a clear `NOT SUPPORTED` message when `--sheet` is passed on Linux (or draw a simple grid/composite with the portable `Bitmap` in a follow-up).
5. **CLI Entry Point & Build System**:
   - Currently `@main` lives inside `Mistara.swift` alongside `AppKit`/`SwiftUI`.
   - Adopt **Swift Package Manager (`Package.swift`)** with clean targets:
     - `MistaraCore` — cross-platform library (`Kotlin`, `Settings`, `Options`, `Quick`, `Renderer`, `Machine`, `Measure`, `Review`, portable `Platform` + `Bitmap` helpers).
     - `mistara` — cross-platform CLI executable target (`@main` dispatching `Command.all`).
     - `MistaraApp` (macOS only, or keep `build.sh` bundling `Mistara.app` from `MistaraCore` + `Mistara.swift`/`Look.swift`/`Sheet.swift`).
   - Note: `Compile.java` must be found relative to the binary (macOS: `Mistara.app/Contents/Resources/Compile.java`; Linux: `../share/mistara/Compile.java` or alongside the binary in the tarball).
6. **Tests (`test.sh`)**:
   - Currently `#!/bin/zsh` and uses macOS-only `plutil`, `sed -i ""`, and zsh built-ins (`print`, `${var:t}`, `${0:A:h}`).
   - Port core CLI test suite to POSIX `bash` (works on both macOS and Linux), leaving only the `Info.plist`/icon check gated to macOS.
7. **Linux GUI (Out of Scope for Phase 1)**:
   - The macOS window (`Look.swift`, `Sheet.swift`, `Mistara.swift`) is native SwiftUI/AppKit. Rewriting a GUI for Linux (e.g., GTK4/Adwaita or web UI) is a separate project and should be considered only after the Linux CLI is stable and shipped.

---

## Target Platform Matrix

| Platform | Arch | Artifact | Contents | Runner |
|---|---|---|---|---|
| **macOS** | `arm64` (Apple Silicon) | `mistara-<ver>-macos-arm64.tar.gz` (or `.zip`) | `Mistara.app` (GUI + CLI + `Compile.java` + `Mistara.icns`) | `macos-15` / `macos-26` |
| **macOS** | `x86_64` *(optional)* | `mistara-<ver>-macos-x86_64.tar.gz` | `Mistara.app` (if Intel Mac support is desired) | `macos-13` / cross-build |
| **Linux** | `x86_64` | `mistara-<ver>-linux-x86_64.tar.gz` | `mistara` binary + `Compile.java` + `LICENSE` + `README.md` | `ubuntu-24.04` |
| **Linux** | `arm64` | `mistara-<ver>-linux-arm64.tar.gz` | `mistara` binary + `Compile.java` + `LICENSE` + `README.md` | `ubuntu-24.04-arm` (or cross-compile) |

> [!NOTE]
> Every release also includes `SHA256SUMS.txt` generated from all uploaded archives.

---

## Release Workflow Design (`.github/workflows/release.yml`)

### Triggers
- `push.tags: ["v*"]` (e.g., `v0.1.0`, `v0.2.0-beta.1`)
- `workflow_dispatch` with optional `dry_run` boolean input for testing builds without publishing a GitHub Release.

### Permissions
- `contents: write` (only on the `publish` job, to create the GitHub Release and upload artifacts).
- `contents: read` on all build jobs.

### Job Graph

```mermaid
flowchart LR
    T["Tag push (v*)"] --> M["build-macos (arm64)"]
    T --> LX["build-linux (x86_64)"]
    T --> LA["build-linux (arm64)"]
    M --> P["publish (checksums + GitHub Release)"]
    LX --> P
    LA --> P
```

### Job Responsibilities
1. **`build-macos`**:
   - Checkout repository.
   - Verify tag version matches app version (or inject version from tag).
   - Run `./build.sh` and `./test.sh` (all CLI + `Info.plist`/icon checks).
   - Package `Mistara.app` into `mistara-${VERSION}-macos-arm64.zip` (preserving symlinks/executable bits with `ditto -c -k --keepParent`).
   - Upload artifact.
2. **`build-linux` (matrix: `x86_64`, `arm64`)**:
   - Checkout repository.
   - Install Swift toolchain (`swift-actions/setup-swift@v2` pinned to a tested Swift 6.x release) and any native build dep (if using `libpng`; none if pure-Swift or vendored `stb_image`).
   - Run `swift build -c release` (static stdlib if practical for distro portability, e.g. `--static-swift-stdlib`).
   - Run Linux CLI test suite (`./test.sh`).
   - Stage `mistara`, `Compile.java`, `LICENSE`, `README.md` into `mistara-${VERSION}-linux-${ARCH}/` and archive as `.tar.gz`.
   - Upload artifact.
3. **`publish`**:
   - `needs: [build-macos, build-linux]`
   - Skip if `inputs.dry_run == true`.
   - Download all build artifacts into `dist/`.
   - Generate `dist/SHA256SUMS.txt` (`sha256sum * > SHA256SUMS.txt`).
   - Extract release notes from `CHANGELOG.md` matching the tag version (fallback to GitHub auto-generated notes).
   - Publish GitHub Release using `softprops/action-gh-release@v2` (mark as prerelease automatically when tag contains `-`).

### CI Update (`.github/workflows/test.yml`)
- Expand existing `test.yml` to run tests on **both** `macos` and `ubuntu-24.04` on every push to `main` and every pull request.
- Keep the `!github.event.repository.private` guard on macOS if repository billing matters; Ubuntu runners are always cheap/free.

---

## Risks & Open Decisions

1. **Image decoder choice on Linux**:
   - *Option A*: Vendor single-header `stb_image.h` as a tiny C SwiftPM target (zero system runtime deps, fast, handles all PNG variants cleanly).
   - *Option B*: Link system `libpng` via pkg-config (smaller repo, requires `libpng` installed on user machines).
   - *Option C*: Pure-Swift PNG decoder (zero C code, more maintenance for interlaced/16-bit PNGs).
   - **Recommendation**: Option A (`stb_image.h`) or static `libpng`, so the Linux tarball works out of the box on Ubuntu/Fedora/Arch without extra `apt install` steps.
2. **Swift static stdlib on Linux**:
   - `--static-swift-stdlib` makes the binary self-contained across distros, but test whether `Foundation`/ICU data behaves cleanly.
3. **macOS code signing / notarization**:
   - Currently `build.sh` ad-hoc signs (`codesign -s - -f`). Distributing a downloadable `.zip` works with right-click open / `xattr -cr`, or can later add Apple Developer ID signing & notarization via GitHub Secrets.
4. **Linux `--sheet` support**:
   - Recommend shipping Linux CLI without SwiftUI `--sheet` rendering in Phase 1 (exit 2 with clear message), then optionally implementing simple software sheet compositing later.
5. **macOS Intel (`x86_64`)**:
   - Current README explicitly states Apple Silicon (`arm64`) only. Keep `arm64` as the default; only add `x86_64` if requested.
