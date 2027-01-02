---
name: mistara
description: >-
  Review Jetpack Compose @Preview UI from the command line using Mistara.
  Use after creating or modifying Jetpack Compose UI, screens, panels, sheets,
  or @Preview functions to verify spacing against the project's scale, minimum
  touch target sizes, clipped or squeezed controls, text overflow or word breaks,
  TalkBack accessibility labels, WCAG color contrast, and visual/layout diffs
  across device sizes, font scales, themes, and locales.
---

# Mistara — Jetpack Compose UI Review Skill

Use **Mistara** (`mistara`) to render Jetpack Compose `@Preview` functions and get a structured text report with exact `File.kt:line` findings—without needing to visually inspect screenshots for layout, spacing, or accessibility bugs.

## 1. Check Installation

Before running reviews, verify that `mistara` is available:

```sh
command -v mistara && mistara --version
```

On macOS, if installed as an app bundle without a symlink:

```sh
/Applications/Mistara.app/Contents/MacOS/Mistara --version
```

If `mistara` is not installed, install it using the instructions below.

## 2. Install Mistara

### From GitHub Releases (Recommended)

Fetch the latest release tag (or substitute a specific version such as `0.2.0`) from `https://github.com/mibrahimdev/Mistara/releases`:

#### Linux (`x86_64` or `arm64`)

```sh
ARCH=$(uname -m)
case "$ARCH" in
  x86_64)  ARCH=x86_64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  *) echo "Unsupported arch: $ARCH" >&2; exit 1 ;;
esac

VER=$(curl -fsSL https://api.github.com/repos/mibrahimdev/Mistara/releases/latest \
  | sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' | head -1)

BASE="https://github.com/mibrahimdev/Mistara/releases/download/v${VER}"
ARCHIVE="mistara-${VER}-linux-${ARCH}.tar.gz"

mkdir -p /tmp/mistara-install && cd /tmp/mistara-install
curl -fsSLO "${BASE}/${ARCHIVE}"
curl -fsSLO "${BASE}/SHA256SUMS.txt"
grep " ${ARCHIVE}\$" SHA256SUMS.txt | sha256sum -c -
tar -xzf "${ARCHIVE}"

# Install binary + Compile.java (required for fast incremental renders)
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/mistara"
install -m 755 "mistara-${VER}-linux-${ARCH}/mistara" "$HOME/.local/bin/mistara"
install -m 644 "mistara-${VER}-linux-${ARCH}/Compile.java" "$HOME/.local/share/mistara/Compile.java"
```

Ensure `$HOME/.local/bin` is on `PATH`. Keep `Compile.java` either beside `mistara` or in `<prefix>/share/mistara/Compile.java` (so Mistara finds it automatically for fast renders).

#### macOS (Apple Silicon, macOS 14+)

```sh
VER=$(curl -fsSL https://api.github.com/repos/mibrahimdev/Mistara/releases/latest \
  | sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' | head -1)

BASE="https://github.com/mibrahimdev/Mistara/releases/download/v${VER}"
ARCHIVE="mistara-${VER}-macos-arm64.zip"

mkdir -p /tmp/mistara-install && cd /tmp/mistara-install
curl -fsSLO "${BASE}/${ARCHIVE}"
curl -fsSLO "${BASE}/SHA256SUMS.txt"
grep " ${ARCHIVE}\$" SHA256SUMS.txt | shasum -a 256 -c -
ditto -x -k "${ARCHIVE}" /Applications
mkdir -p "$HOME/.local/bin"
ln -sf /Applications/Mistara.app/Contents/MacOS/Mistara "$HOME/.local/bin/mistara"
# Ensure "$HOME/.local/bin" is on PATH (or alias mistara=/Applications/Mistara.app/Contents/MacOS/Mistara)
```

#### Build from Source (Fallback)

```sh
git clone https://github.com/mibrahimdev/Mistara.git
cd Mistara
# macOS (Xcode 16+):
./build.sh /Applications
mkdir -p "$HOME/.local/bin"
ln -sf /Applications/Mistara.app/Contents/MacOS/Mistara "$HOME/.local/bin/mistara"

# Linux (Swift 6.0+):
swift build -c release --product mistara
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/mistara"
install -m 755 .build/release/mistara "$HOME/.local/bin/mistara"
install -m 644 Resources/Compile.java "$HOME/.local/share/mistara/Compile.java"
```

### Runtime Prerequisites

Mistara delegates preview rendering to Google's `android` CLI and the project's Gradle/JDK/Android SDK:

1. **Google `android` CLI** (with `android preview render`):
   - Linux `x86_64`: `curl -fsSL https://dl.google.com/android/cli/latest/linux_x86_64/install.sh | bash`
   - Linux `arm64`: `curl -fsSL https://dl.google.com/android/cli/latest/linux_arm64/install.sh | bash`
   - macOS: `brew install --cask android-cli && android update`
2. **Android SDK**: detected from `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `local.properties`, or default (`~/Android/Sdk` on Linux, `~/Library/Android/sdk` on macOS).
3. **JDK 17+**: needed for project builds and fast incremental renders (`Compile.java`).

## 3. Standard UI Review Workflow

Run commands from the Android project root (the directory containing `gradlew`):

### Step 1: Discover Files with `@Preview` Functions

```sh
mistara list .
```

Reads Kotlin sources directly (no Gradle build) and outputs JSON with each file's `name`, `id` (relative path), `module`, and `previews`.

### Step 2: Review Every Changed Compose File

```sh
mistara review . <File>
```

- `<File>` can be a basename (`PostCards`) or relative path (`app/src/main/kotlin/ui/PostCards.kt`) when multiple files share a name.
- Optionally pass specific preview names: `mistara review . <File> <PreviewA> <PreviewB>`.
- The first render builds with Gradle; subsequent Kotlin-only edits render in ~1–3 seconds without Gradle via the warm `Compile.java` daemon.

### Step 3: Check Responsive Layouts & Font Scaling

Whenever a **screen, panel, dialog, or sheet layout** is new or changed, also run:

```sh
mistara review . <File> <Preview> --devices
```

- Renders across 9 device sizes (covering every Android window size class) at font scales `1` and `2` (18 variants per preview; cap is 120 pictures per run).
- If the layout branches at window size class boundaries, also run:

```sh
mistara review . <File> <Preview> --breakpoints
```

- For targeted checks (theme, font, RTL/locale, custom widths):

```sh
mistara review . <File> --dark --font 1,2 --locale ar
mistara review . <File> --screen 320,600,840
```

### Step 4: Compare Against Another Branch / Worktree

Before opening or reviewing a PR, diff rendered layouts and pixels against the base worktree:

```sh
mistara review . <File> --against ../main
```

### Step 5: Inspect Structure or Pre-Rendered Folders

- Add element hierarchy (`name`, `file:line`, `WxH@x,y`, text, `tap`):
  ```sh
  mistara review . <File> --outline
  ```
- Re-read cached renders without re-rendering:
  ```sh
  mistara review . <File> --keep
  ```
- Check an existing folder of `android preview render --component-tree` PNG + JSON files:
  ```sh
  mistara check build/previews
  ```

## 4. Reading Output & Exit Codes

| Exit Code | Meaning | Action |
|---|---|---|
| `0` | Nothing off | Review complete. |
| `1` | One or more findings | Inspect each reported `File.kt:line`, verify in code, and fix genuine UI issues. |
| `2` | Could not render or could not check everything | Read the `NOT RENDERED` / `NOT CHECKED` / error line and resolve before trusting the result. |

### Report Sections

- **`SPACE off the scale`**: Gaps and paddings not on `mistara.json`'s `scale` (default `[2, 4, 8, 12, 16, 20, 24, 28, 32]` dp).
- **`TOUCH under 48 dp`**: Clickable targets whose effective touch area (accounting for overlapping neighbors) is below minimum size.
- **`CUT OFF or squeezed`**: Interactive controls shrunk below 75% of requested size, less than two-thirds inside the window, or given zero room (`no room at all` requires an options run like `--font 1,2` or `--devices`).
- **`TEXT that breaks in a word, ends in … or is cut`**: Requires an options flag (`--font 1,2`, `--devices`, etc.); plain `review` prints `not checked`.
- **`TALKBACK reads no name`**: Pressable/editable elements with neither `contentDescription` nor inner text (state alone like "checked" does not count).
- **`CONTRAST under 4.5`**: WCAG 2.2 AA contrast measured from rendered pixels (large text / low-density threshold `3.0`).
- **`CHANGED since ...`**: Size, position, added/removed elements, and pixel diff percentage versus previous render or `--against`.

> **Verify before editing**: Mistara is an alpha tool and findings can occasionally be false positives (e.g., custom `Arrangement` variables, `Modifier.offset`, or transparent backgrounds without `showBackground = true`). Read the cited `File.kt:line` before changing UI, and open the cached PNG only when judging visual aesthetics.

## 5. Project Configuration (`mistara.json`)

Place an optional `mistara.json` beside `gradlew` to customize checks:

```json
{
  "module": ":app",
  "scale": [2, 4, 8, 12, 16, 20, 24, 28, 32],
  "touch": 48,
  "widestGap": 32,
  "accepted": [
    { "file": "ProfileScreen.kt", "space": 10, "why": "approved with design" }
  ],
  "ownSizes": [],
  "ownTouch": 48,
  "locales": ["en", "ar"]
}
```

## 6. Troubleshooting

- **Stale classes or `NOT CHECKED` text checks**: Re-run with `--gradle` to bypass fast compilation.
- **Wrong Gradle module**: Set `{"module": ":your-app-module"}` in `mistara.json`.
- **`--sheet` fails on Linux**: Sheet image compositing is currently macOS-only (`Mistara.app`) and exits with `2` on Linux.
- **Transparent preview background (`stand on nothing`)**: Add `showBackground = true` to the `@Preview` annotation so contrast can be measured.
- **Cache location**: Defaults to `~/.cache/mistara` (or `$XDG_CACHE_HOME/mistara`) on Linux and `~/Library/Caches/Mistara` on macOS; override with `MISTARA_CACHE`.
