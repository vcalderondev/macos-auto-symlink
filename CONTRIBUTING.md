# Contributing to AutoSymlink

Thanks for your interest in improving AutoSymlink! This document describes how the project is
organised and the rules every change follows.

## Ground rules

- **English everywhere**: code, comments, commit messages, issues, pull requests and docs.
  User-facing text is the only exception — it lives in the localization files.
- **`main` is protected**: no force-pushes or deletion; changes land through pull requests with a
  green CI.
- **Safety first**: AutoSymlink moves user data. Any change to `LinkManager` must keep the
  "copy → set aside → link → delete" order, roll back on failure, and be covered by `--self-test`.
- Be respectful — see the [Code of Conduct](CODE_OF_CONDUCT.md).

## Getting started

Requirements: macOS 13+ and the Xcode Command Line Tools (Swift 5.9+). Xcode is optional.

```bash
./build.sh                                                     # build/AutoSymlink.app
build/AutoSymlink.app/Contents/MacOS/AutoSymlink --self-test   # core logic tests
Tools/check-localizations.sh                                   # localization completeness
```

Never test destructive changes against your real `~/Library`. `--self-test` uses temporary folders;
pass a path on another drive to exercise the cross-volume code path.

## Project layout

```
Sources/AutoSymlink/
  AutoSymlinkApp.swift   App entry point, menu bar extra, AppDelegate (window, notifications)
  AppStore.swift         Observable app state and user actions
  AppScanner.swift       Finds installed apps and their data folders
  LinkManager.swift      Move & link / restore (the only code that changes the disk)
  DirectoryWatcher.swift Watches /Applications for new apps
  Notifier.swift         User notifications
  Views.swift            SwiftUI views
  L10n.swift             L(_:) localization helper
  SelfTest.swift         --self-test and --scan developer commands
Resources/
  Info.plist
  Localization/<lang>.lproj/Localizable.strings
design/icon/             App icon: PNG masters, preview and SVG layers for Icon Composer
Tools/                   Icon renderer and localization checker
build.sh                 Builds, packages, signs (ad-hoc) and optionally installs the app
```

## Code style

- Swift 5 language mode, 4-space indentation, lines up to ~120 characters.
- Prefer small, focused types; keep disk I/O in `LinkManager`/`AppScanner` and off the main thread.
- UI state lives in `AppStore` (`@MainActor`). Local view state uses `ObservableObject` +
  `@StateObject` rather than `@State`, so the app still builds with the Command Line Tools
  (they don't ship the SwiftUI macro plugin).
- Document *why*, not *what*, in comments.

## Localization

All user-facing strings go through `L("key", args…)`. Never put literal UI text in views.

- Keys are dotted and grouped by area: `menu.*`, `main.*`, `error.*`, `notification.*`, …
- When a string has more than one argument, use positional specifiers (`%1$@`, `%2$ld`).
- Avoid plural-dependent phrasing (`"Linked: %ld"` instead of `"%ld folder(s) linked"`).
- Add every new key to **all** languages. `Tools/check-localizations.sh` (also run in CI) fails if
  a key is missing or unused.

**Adding a language**: copy `Resources/Localization/en.lproj` to `<code>.lproj`, translate it, add
the code to `CFBundleLocalizations` in `Resources/Info.plist`, and list it in the README.

## App icon

The icon is generated from code so it can be reviewed and changed like anything else:

```bash
swift Tools/render-icon.swift png light design/icon/AppIcon-light.png
swift Tools/render-icon.swift png dark  design/icon/AppIcon-dark.png
swift Tools/render-icon.swift svg design/icon/layers     # layers for Icon Composer
```

It follows Apple's Liquid Glass icon guidelines: a full-bleed background plus a few simple
foreground layers (folder and chain), no baked-in effects in the SVG layers.

## Commits

We use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<optional scope>): <imperative summary, lower case, no period>

<optional body: what and why>
```

Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `i18n`.
Examples:

```
feat(scanner): detect data folders named after the bundle ID
fix(link): roll back when the symlink can't be created
i18n: add Italian translation
```

Keep commits focused; one logical change per commit.

## Branches and pull requests

1. Branch from `main`: `feat/<short-name>`, `fix/<short-name>`, `docs/<short-name>`, …
2. Make sure `./build.sh`, `--self-test` and `Tools/check-localizations.sh` pass.
3. Open a pull request using the template; describe what changed and how you tested it.
4. CI must be green before merging. Pull requests are squash-merged with a Conventional Commit title.

## Releases

1. Update `CHANGELOG.md` (move items from *Unreleased* to the new version).
2. Tag the release commit on `main`: `git tag v1.2.3 && git push origin v1.2.3`.
3. The *Release* workflow builds the app with that version, zips it and publishes a GitHub Release.

Versions follow [Semantic Versioning](https://semver.org/).
