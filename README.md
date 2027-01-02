![Mistara, مسطرة: measures Jetpack Compose previews on your Mac](docs/social.png)

# Mistara

Mistara (المسطرة, "the ruler") is a small Mac app for reviewing Jetpack Compose UI. It renders the `@Preview` functions of a project and draws a grid over them. Gaps that are not on the project's spacing scale turn red. The same checks run from the command line and come back as text, so a coding agent can review UI without reading a picture. The command line also runs on **Linux** (x86_64 and arm64); the window stays macOS-only.

**Mistara is an alpha.** Commands, settings and the report can still change, and a finding can be wrong: look before you change your UI. [Report what is wrong](#report-a-problem).

![The Mistara window](docs/window.png)

The pictures on this page show JetNews from Google's [compose-samples](https://github.com/android/compose-samples), Copyright The Android Open Source Project, Apache 2.0.

## What the others do

| Tool | What it checks | What Mistara adds |
|---|---|---|
| [Compose lint checks](https://developer.android.com/develop/ui/compose/tooling/lint) | Mistakes in the code | Measures what was drawn |
| [Compose UI Check](https://developer.android.com/develop/ui/compose/tooling/debug) in Android Studio | Previews in many configurations: text stretched on large screens, low contrast | Your own spacing scale, a text report with file and line, and what changed against another worktree |
| [Accessibility Scanner](https://support.google.com/accessibility/android/answer/6376570) | The running app: labels, touch sizes, contrast | The same questions about previews, before the app runs |

Mistara sees previews only. Test the app itself with TalkBack and Accessibility Scanner too.

## What you need

- A Mac with Apple silicon and macOS 14 or newer, **or Linux** (x86_64 or arm64) for the command line
- Xcode 16 or newer, or its command line tools, to build Mistara on a Mac (`xcode-select --install`). It was built with Xcode 27.3. On Linux, a Swift 6.0 or newer toolchain builds it from source
- Google's `android` command with `android preview render` (`brew install --cask android-cli` on a Mac, then `android update`; on Linux, `curl -fsSL https://dl.google.com/android/cli/latest/linux_x86_64/install.sh | bash`, or `linux_arm64` on arm64)
- What the project itself needs to build: the Android SDK and a JDK

Mistara looks for the SDK in `~/Library/Android/sdk` on a Mac and `~/Android/Sdk` on Linux, unless `ANDROID_HOME` (or `ANDROID_SDK_ROOT`) or the project's `local.properties` says otherwise. If the Mac has no other JDK, it uses the one inside Android Studio; on Linux it also looks on the PATH and in `/usr/lib/jvm`. [Fast renders](#fast-renders) need Java 17 or newer.

### Tested versions

| Gradle | Android Gradle plugin | Kotlin | Compose BOM | |
|---|---|---|---|---|
| 9.8.0 | 9.5.3 | 2.5.0 | 2026.12.00 | works |
| 9.6 | 9.4.1 | 2.4.20 | 2026.09.00 | works |
| 8.1 | 8.1.0 | 1.8.0 | 2023.08.00 | not supported: names are missed, and options do not render |

All with `android` 1.1.17205650. The versions between them were not tried. In a project with Kotlin older than 2.4.0 a note says so, in the report and under an error. Mistara reads the version from the build, or from the version catalog and the top build files. When a render fails and it finds no version, it names the oldest one that it supports.

### When `android` changes

Mistara reads what Google's `android` writes, and Google can change that. These are the parts it needs:

- the commands `android preview render`, `preview list` and `preview release`. When one fails, the report says NOT RENDERED with the error
- in each tree: `densityDpi`, `components`, `name`, `bounds`, `children`, `sourceLocation`, `modifiers` with `padding`, `touchBounds`, and `semantics` with `text` and `actions`. When one of them has another name or form, the report says NOT CHECKED and exits with 2

Another name for a smaller part, such as `contentDescription`, `role`, `disabled`, `editable` or `mergingSemantics`, passes without a word and can make findings wrong: an element with a description would be listed as without a name. After an update of `android`, review a file whose result you know.

## Install

From a release, download the archive for your system and verify it against `SHA256SUMS.txt`:

```sh
# Linux: check first, then unpack
sha256sum -c --ignore-missing SHA256SUMS.txt
tar -xzf mistara-0.2.0-linux-x86_64.tar.gz

# macOS: check first, then unpack
grep mistara-0.2.0-macos-arm64.zip SHA256SUMS.txt | shasum -a 256 -c -
ditto -x -k mistara-0.2.0-macos-arm64.zip /Applications
```

The Linux archive holds the `mistara` command with `Compile.java` beside it, which the fast renders need: keep the two together, or put `Compile.java` in `<prefix>/share/mistara/`.

Or build it:

```sh
git clone https://github.com/mibrahimdev/mistara.git
cd mistara
./build.sh /Applications                  # macOS: Mistara.app
swift build -c release --product mistara  # Linux: .build/release/mistara
```

To update, run `git pull` and then `./build.sh /Applications` again.

## The window

1. Press **Open…** and choose a project, the folder with `gradlew`. Mistara opens it again next time.
2. Press play beside a file, or ⌘R for the open one. The first render of a project builds it, so it takes as long as a build. Later renders take one to a few seconds: see [Fast renders](#fast-renders).
3. Point at an element to read its size. Click it, then point at another element to read the distance.

| Control | What it does |
|---|---|
| Grid (⌘G), 4 dp / 8 dp | The red grid |
| All spaces (⇧⌘A) | Shows every measured gap, not only the wrong ones |
| Touch (⌘T) | Marks touch areas that are too small |
| TalkBack (⌘B) | Marks what people can press or type in, and TalkBack has no name for |
| Live | Renders the open preview again each time a Kotlin file is saved |
| Options (⇧⌘O) | Renders versions of the open preview with another theme, screen, font size or language |
| Sheet (⇧⌘S) | Shows all previews of the file, or all versions, side by side. **Save…** makes one picture of them |
| Compare | Wipes between this render and the one before, or the same preview in another worktree |

The menu under the name lists the worktrees of the open project. You can also open or drop a folder of PNG and JSON files made by `android preview render --component-tree`.

### Options

![Four versions of each preview, side by side](docs/options.png)

Turn on **Options** and choose values. More than one value gives every combination, for example light and dark at font 1 and 2. ⌘R renders the versions of the open preview. The play button beside a file renders them for all its previews.

| Option | Values |
|---|---|
| Theme | Light, dark |
| Screen | A width of 320, 360, 412, 600, 840, 1200 or 1600 dp, or a whole screen: the six of Google's `@PreviewScreenSizes` (phone, phone in landscape, foldable, tablet, tablet in landscape, desktop), a small phone upright and in landscape, and a foldable in landscape. **All breakpoints** takes the windows on both sides of each limit of the window size classes |
| Font | The seven sizes of Google's `@PreviewFontScale`, 0.85 to 2 |
| Language | English and Arabic (right to left), or the `locales` in `mistara.json` |

Everything else stays as the preview has it. The project's files are not touched: Mistara adds a generated Kotlin file to that one build.

A preview can fix a setting in its own code, such as `AppTheme(darkTheme = true)`. Then the option cannot change it. Mistara renders each version beside a control and says so: "Theme changes nothing on CardPreview". To make a preview follow the option, let its theme follow the system: `AppTheme { … }`, with `uiMode` in the annotation for dark.

## The command line

On Linux the same commands are the `mistara` binary; the window, and saving a picture with `--sheet`, are macOS-only there (`--sheet` says so and exits 2).

```sh
alias mistara=/Applications/Mistara.app/Contents/MacOS/Mistara   # on Linux: the mistara binary from the archive

mistara review . PostCards                         # render one Kotlin file and report
mistara review . PostCards --against ../main       # what changed since another worktree or clone
mistara review . PostCards --outline               # add every element with its size, position and text
mistara review . PostCards --dark --font 1,2 --locale ar        # versions with other settings
mistara review . PostCards --screen all --sheet sheet.png       # all nine screens, saved as one picture
mistara review . Home HomePreview --devices        # one preview on all nine screens, each with font 1 and 2
mistara review . Home HomePreview --breakpoints    # one preview on both sides of each window size class limit
mistara check build/previews                       # the same report for a folder of PNG and JSON
mistara review . PostCards --gradle                # render with Gradle, also when the fast way could
mistara help
```

`review` prints gaps off the scale, small touch areas, buttons that are cut off or squeezed, texts that do not fit, elements that TalkBack has no name for, text contrast under 4.5, and what changed, each with its file and line. It exits with 0 when nothing is off, 1 when something is, and 2 when it could not render or could not check everything. Then a line says why: it starts with NOT RENDERED or NOT CHECKED, or it names the file, the preview or the option that Mistara does not know.

### On Linux, in pictures

Captured from the packaged `mistara` binary on Linux x86_64 (Swift 6.1.2 build, standard library linked in — no Swift toolchain needed to run it):

![mistara check on a folder of pictures: a gap off the scale, a small touch target and low contrast, each with its file and line](docs/linux-check.png)

![mistara review on a real Compose project: first the 10 dp gap it finds, then the same file edited to 12 dp rendering without Gradle in 2.0 s, then an options render at font 2 with nothing off](docs/linux-review.png)

The preview it rendered, and the fixture suite at the end of a run:

![The rendered CardPreview: the words Hello and World with the gap between them](docs/linux-preview.png)

![./test.sh on Linux: the last checks are ok, including the Linux ones for --sheet, a packaged binary and the XDG cache folder](docs/linux-tests.png)

Verified end to end on Linux: `./test.sh` passes all 72 checks, with picture readings (contrast included) byte-for-byte the same as on a Mac; a real project (Gradle 9.8.0, Android Gradle plugin 9.5.3, Kotlin 2.5.0, Compose BOM 2026.12.00, `android` 1.1.17205650, JDK 17) renders through Gradle, then renders again without Gradle after an edit, and `test/same.sh` finds the fast and Gradle pictures and trees the same. Each release is built and smoke-tested for Linux x86_64 and arm64 by GitHub Actions (see `.github/workflows/release.yml`); arm64 hardware and a fully static (musl) binary are still to be tried.

When two files have the same name, name one by its path in the project, as the message shows it.

### AI Agent Skill

Mistara ships an Agent Skill in [skills/mistara/SKILL.md](skills/mistara/SKILL.md) with installation, prerequisites, review workflow, exit codes, and troubleshooting for AI coding agents.

Install the skill with the `skills` CLI (works with Antigravity, Claude Code, Codex, Cursor, and other Agent Skills–compatible tools):

```sh
npx skills add mibrahimdev/Mistara
```

Or copy `skills/mistara/` directly into your agent's skills directory:

| Agent | Project-local path | User-global path |
|---|---|---|
| Antigravity / Gemini CLI / Codex | `.agents/skills/mistara/` | `~/.gemini/config/skills/mistara/` or `~/.codex/skills/mistara/` |
| Claude Code | `.claude/skills/mistara/` | `~/.claude/skills/mistara/` |
| Cursor | `.cursor/skills/mistara/` | `~/.cursor/skills/mistara/` |

```sh
# Example: install globally for Antigravity / Gemini CLI
mkdir -p ~/.gemini/config/skills/mistara
curl -fsSL https://raw.githubusercontent.com/mibrahimdev/Mistara/main/skills/mistara/SKILL.md \
  -o ~/.gemini/config/skills/mistara/SKILL.md
```

For a minimal project rule in `AGENTS.md`:

> After a UI change, run `mistara review . <File>` for each changed file with previews. When the layout of a screen, panel or sheet is new or changed, also run `mistara review . <File> <Preview> --devices`. Read its text. Open the picture only to judge looks.

### Screens of other sizes

Run `--devices` when a layout is new or changed. It renders the named previews on nine screens with font size 1 and 2, and lists every button that does not fit:

```
CUT OFF or squeezed: 2
  Send: 12x40, asks for 40x40 ShareSheet.kt:294 | sheet · foldable-landscape
  Next: 25 % is inside the window Pager.kt:62 | pager · small
```

- **Squeezed:** the element, a part of it, or what is drawn under its touch layer has less than three quarters of the size in its code.
- **Cut off:** less than two thirds of it is inside the window. A touch area may pass the edge a little, and what scrolls into view is not listed.
- **No room at all:** nothing is left of it. `android` leaves such an element out of the tree, so only a render with an option, such as `--font 1,2` or `--devices`, finds it. The line then names the layout around it.

The report starts with the [window size class](https://developer.android.com/develop/ui/compose/layouts/adaptive/use-window-size-classes) of each screen. The nine screens cover every class:

```
WINDOW width compact: phone, small | medium: foldable, tablet, small-landscape | expanded: phone-landscape, foldable-landscape | large: tablet-landscape | extra-large: desktop
WINDOW height compact: phone-landscape, small-landscape | medium: phone, foldable, tablet-landscape, small, foldable-landscape | expanded: tablet, desktop
```

When a layout changes at a width or a height, also run `--breakpoints`: twelve windows, 599 and 600 dp wide, 839 and 840, 1199 and 1200, 1599 and 1600, then 479 and 480 dp high, 899 and 900.

The preview must take its size from the window. One that passes a fixed height or width to its content looks the same on every screen, and nothing is found.

Name the previews of whole screens, panels and sheets. One run renders at most 120 pictures.

### Texts that do not fit

With an option, such as `--font 1,2` or `--devices`, every text also says whether it fits:

```
TEXT that breaks in a word, ends in … or is cut: 3
  "System" breaks as Syste / m ThemeCard.kt:119 | tiles · small · font 2
  "Notifications from friends" ends in … Row.kt:40 | row · 320 dp · font 2
  "Terms of use" is cut after 1 line Footer.kt:12 | footer · 320 dp · font 2
```

A render without options does not ask the texts, and the report says "not checked". A break is not listed where the text has `Hyphens.Auto`, or in a script without spaces between words, such as Japanese or Thai. A text without opacity is left out.

### Touch areas

Android asks for [48x48 dp](https://developer.android.com/develop/ui/compose/accessibility/api-defaults#minimum-target-sizes). Compose makes the touch area of a small element larger than what is drawn, also where a neighbour is in the way. Where two areas lie over each other, a press goes to the nearer element, so Mistara gives each one the part up to the middle between them. Of three 24 dp icons in a row without gaps, the middle one is 24 dp wide to a finger and the outer ones 36, not 48.

### Names for TalkBack

A button that shows only an icon needs a `contentDescription`, or people who use TalkBack hear "button" and nothing more ([Android: label elements](https://developer.android.com/guide/topics/ui/accessibility/principles#label-elements)). Mistara lists every element that can be pressed or typed in and has no name, with the call to fix:

```
TALKBACK reads no name: 1
  Box, Button RoundButton.kt:62, in RoundButton Toolbar.kt:134 | toolbar dark; toolbar light
```

A name is a description or a text, of the element or of a part inside it. As in Compose, a part that can be pressed itself does not count for the element around it. Mistara skips what TalkBack skips: hidden and transparent elements, everything inside `clearAndSetSemantics`, and links in a text.

It is stricter than Google's Accessibility Scanner in one point: a state alone, such as "checked", is not a name. A label on the action (`onClickLabel`) is not in the tree, so an element that has only that is listed too.

## Settings

Put a `mistara.json` beside the project's `gradlew`. Every key is optional. A change counts from the next render.

| Key | Default | Meaning |
|---|---|---|
| `scale` | `[2, 4, 8, 12, 16, 20, 24, 28, 32]` | The allowed gaps, in dp |
| `touch` | `48` | The least width and height of a touch area, in dp |
| `module` | `":app"` | The Gradle module to render through. It must depend on the modules that hold the previews |
| `accepted` | `[]` | Gaps off the scale that somebody approved: `[{"file": "ProfileScreen.kt", "space": 10, "why": "approved with the design"}]`. They are no longer listed, and the report says how many there are |
| `widestGap` | `32` | A wider gap between two elements is free space and is not judged. A padding is judged at any width |
| `ownSizes` | `[]` | Kotlin files with sizes of their own, such as the keys of a keyboard. Their gaps are not judged, and neither are rows of five or more boxes of one height |
| `ownTouch` | `48` | The least height of a touch area in those files, in dp |
| `locales` | `["en", "ar"]` | The languages to choose from in the window |

## How it works

Mistara finds the previews by reading the Kotlin source, so the list needs no build. It then runs `android preview render --daemon --component-tree`, which gives a picture and a tree of elements with their bounds, and measures the gaps in that tree: in rows and columns, and in the rows and columns of grids and flow rows. Contrast is measured from the pixels.

Some things are left out, because nobody can fix them in the place that is named:

- the colours of a text that has only emoji
- the gaps in a row or column with `SpaceBetween`, `SpaceAround` or `SpaceEvenly`: they are what is left over
- touch sizes in a picture of a screen: a part that is drawn smaller, with a density of its own, inside `clearAndSetSemantics`. Its gaps and sizes are compared at the scale of the picture
- the gaps inside a part of a library, such as a Material `Snackbar`, the room that a Material control keeps around itself for its touch area, and the room above an `OutlinedTextField` for its label
- the contrast of what is disabled, as in [WCAG 1.4.3](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html)

Only one render runs at a time on a machine, across all windows and agents. Pictures are kept in `~/Library/Caches/Mistara` on a Mac and `~/.cache/mistara` on Linux (`$XDG_CACHE_HOME` counts), one folder per project; the environment variable `MISTARA_CACHE` names another folder. Versions with other settings go through the temporary folder first. Those of [another Mac](#render-on-another-mac) go to a folder of their own, which no render reads.

### Fast renders

After an edit Mistara does not call Gradle when it can do without. It compiles only the changed files with a Kotlin compiler that stays warm, and hands the classes to the renderer. The message then ends with "without Gradle".

It learns what it needs from the renders that do use Gradle: which files they saw, and the compiler's arguments of each module that was compiled. So the first edit in a module still takes Gradle's time.

Gradle does the render when another file could be affected, or when Mistara cannot be sure:

- something else than Kotlin changed (a resource, a build file), or a file was deleted
- a signature, a parameter name, a public constant or a type changed, or a function that others can use was inline
- the changed file has a `typealias`
- a source folder holds a link, or some code of the project lies outside its folder
- somebody deleted the cache during the render
- Gradle compiled that file again since the last render, for example from Android Studio
- the code does not compile, or a preview throws. The errors you see are always Gradle's

The renderer keeps the classes it has read. When Gradle has built a module again, also outside Mistara, Mistara makes it let go of them first (`android preview release`), so the picture shows the new code. That render takes about ten seconds more.

The compiler is `Compile.java`. It runs on a Java of 17 or newer with the compiler that Gradle downloaded for the project, takes about 600 MB of memory, and ends after ten minutes without work.

It does not see one kind of mistake: a change that breaks the build of a file you did not touch, such as a type that becomes nullable. The picture is right for the changed files, and the project's own build finds the rest.

## Render on another Mac

The window can run on one Mac while another one renders, over SSH with a key:

```sh
defaults write local.mistara host my-mac                               # or name@my-mac
defaults write local.mistara hostApp /path/to/Mistara.app              # where Mistara is on that Mac, if not in /Applications
defaults write local.mistara repo /path/to/project                     # on that Mac: the project to list
```

Run `ssh my-mac` once in Terminal first, to accept the host. Keep the same version of Mistara on both Macs. On Linux there are no `defaults`: `MISTARA_HOST`, `MISTARA_HOST_APP` and `MISTARA_REPO` say the same, and the machine on the other end runs the Linux `mistara`.

## Limits

- It renders what `android preview render` can: an Android module with `@Preview` functions. Desktop-only and iOS-only Compose projects do not work.
- A preview inside a class is listed when the class can be made without arguments. One in an `inner`, `abstract` or `enum` class, an interface or a function is not listed. In a class or an object it cannot have parameters (`@PreviewParameter`).
- Previews in test folders (`src/test`, `src/androidTest`, `src/commonTest`, `src/screenshotTest` and the like) are not listed, nor is a preview with its name in backticks, or with its annotation after other code on the same line. Links inside the project are not followed.
- The tree does not name `Modifier.offset`, `contentPadding` or `Modifier.padding(PaddingValues(…))`, so they are measured only where they show as a gap between two elements.
- With two or more `padding` calls on one element the tree names only the last one. The others are measured only where they show as a gap.
- The gap beside a `Checkbox` or a `RadioButton` holds the empty room of the control too, so a wrong one can pass.
- `SpaceBetween`, `SpaceAround` and `SpaceEvenly` are recognised when the call says `Arrangement.SpaceBetween`. From a variable or a direct import they are not, and the room that is left over can be listed.
- A fast render does not look at resources outside the project's folder, nor at outside code of a module that Gradle has not compiled since Mistara first rendered the project. After a change there, use `--gradle`.
- Gaps are measured in rows, columns, grids and flow rows. Between parts that stand free, in a `Box` or in a layout of your own that is none of these, they are not, and the report does not say so.
- The contrast of a text is read from the picture. Where the preview draws nothing behind a text, it cannot be, and the report says NOT CHECKED. Give the preview `showBackground = true`.
- A button with no room at all is found when it has a click, a text field or a slider in its semantics, and only in a render with an option.
- A touch area that the edge of the picture cuts is not listed as small.
- In a picture with one pixel per dp a size can be 1 dp off, so a gap 1 dp off the scale is not listed there.
- A text has one contrast: that of its strongest colour. A pale part inside a darker text is not found, nor are pale words in a field with a darker label or icon.
- A text that the picture or its row cuts is not judged for contrast.
- The contrast of icons is not measured. Text from 3 to 4.5 is listed also when it is large, where WCAG allows 3.
- `android preview render` does not draw the status and navigation bars (`showSystemUi`).
- Options do not reach a preview with parameters (`@PreviewParameter`), and the render module must be able to use `@Preview` itself.
- A project in a folder with a space in its path always renders with Gradle.
- An element that takes touches with `pointerInput` and has no semantics is not listed: TalkBack does not know it either.
- `clearAndSetSemantics` is found by reading the source, in the arguments of the call. One that comes from a function of your own (`Modifier.quiet()`) is not seen, so what is inside can be listed by mistake.
- Gaps drawn by hand on a `Canvas` are not in the tree, so they are not measured.
- A text on a gradient or a photo can get a wrong contrast number.
- Under two pixels per dp (the desktop and the tablet) thin letters are drawn paler than their colour, so there only contrast under 3 is listed. The phone finds the rest.
- A picture of a screen is recognised by its sizes: five or more, of which nearly all have the same scale.
- Every user who can read the cache folder can see the pictures in it. Think of that before you set `MISTARA_CACHE` to a shared folder.
- The app has no Apple signature. On the Mac that built it, it just opens. On another Mac, allow it in System Settings > Privacy & Security.

What changed in each version is in [CHANGELOG.md](CHANGELOG.md).

## Report a problem

Open an issue with:

- the command you ran and the whole text it printed
- `mistara --version` and `android --version`
- the versions of Gradle, the Android Gradle plugin, Kotlin and Compose
- the smallest `@Preview` that shows it

For a security problem use **Report a vulnerability** on the Security tab of the repository, not an issue.

## Work on it

Pull requests are welcome. Say what was wrong before, keep one subject per pull request, add a line to `test.sh` that fails without the change, and one to `CHANGELOG.md`.

`./test.sh` builds Mistara (`Mistara.app` on a Mac, the `mistara` command on Linux; `MISTARA_BIN` names a binary to use instead) and checks it against the small project and pictures in `test/`. It needs no Android tools, and GitHub runs it on every pull request, on macOS and on Linux.

`test/same.sh <project> <File> [options]` renders a file the fast way and with Gradle, and compares every picture and tree. It needs `jq`. Run it after an edit in the project, and after every change to `Sources/MistaraCore/Quick.swift` or `Resources/Compile.java`.

| File | Holds |
|---|---|
| `Sources/MistaraCore/Settings.swift` | `mistara.json` and its defaults |
| `Sources/MistaraCore/Measure.swift` | The tree and the measuring |
| `Sources/MistaraCore/Kotlin.swift` | Which class and function a preview is, read from the source |
| `Sources/MistaraCore/Machine.swift` | Finding previews, the other Mac |
| `Sources/MistaraCore/Renderer.swift` | Running `android preview`, the cache |
| `Sources/MistaraCore/Quick.swift`, `Resources/Compile.java` | Renders without Gradle: what to compile, and the compiler that stays warm |
| `Sources/MistaraCore/Options.swift` | Versions with other settings, and the generated file |
| `Sources/MistaraCore/Review.swift` | The command line, the text report and the contrast |
| `Sources/MistaraCore/Bitmap.swift`, `Sources/CStbImage/` | A picture as pixels: ImageIO on a Mac, stb_image on Linux |
| `Sources/MistaraCore/Platform.swift` | Paths, tools and JDKs on a Mac and on Linux |
| `Sources/MistaraApp/Mistara.swift` | The state of the window |
| `Sources/MistaraApp/Look.swift` | The window |
| `Sources/MistaraApp/Sheet.swift` | The red marks, the sheet and the options panel |

## License

Copyright 2026 Mohamed Ibrahim. [Apache License 2.0](LICENSE).
