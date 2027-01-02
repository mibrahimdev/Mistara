# Changes

## 0.2.0

- The command line now runs on Linux (x86_64 and arm64): `list`, `check`, `review`, `trees`, `newest`, `plan`, `classes`, `cleared`, `help` and `--version`, including fast renders without Gradle. The window and `--sheet` stay macOS-only for now
- Each release publishes `mistara-<version>-macos-arm64.zip`, `mistara-<version>-linux-x86_64.tar.gz`, `mistara-<version>-linux-arm64.tar.gz` and `SHA256SUMS.txt`, verified with `sha256sum -c SHA256SUMS.txt`
- Release archives and `--version` share the same version (`VERSION` and `Version.swift`, checked in CI), working outside an app bundle on both macOS and Linux

## 0.1.0

The first public version, an alpha.

- Renders the `@Preview` functions of a project with Google's `android preview render`, in a window and from the command line
- Finds gaps off a spacing scale, small touch areas, cut or squeezed buttons, texts that do not fit, elements without a name for TalkBack, and low contrast, each with its file and line
- Shows what changed since the last render or against another worktree
- Renders versions with another theme, screen, font size and language, without a change in the project
- Renders again without Gradle after most Kotlin edits
- Says NOT CHECKED when it could not check something
