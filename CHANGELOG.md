# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project follows
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-11-28

### Changed
- New apps are announced when installed, and moving their data is offered only once they have
  data that can be moved (with folder count and size), instead of asking up front.

### Added
- Option to quit an open app and move its data right away, from the window or the notification,
  besides moving it when the app quits.
- Detect data in vendor folders (e.g. `Application Support/Google/Chrome`, `Riot Games/Riot Client`).
- Detect `~/Library/Caches` folders.
- Show sandbox containers and app-group containers (e.g. WhatsApp) as protected, read-only entries.
- Detect folders blocked by macOS privacy protection (e.g. Chrome's profile), with buttons to open
  the Full Disk Access settings and reopen the app; statuses refresh when the app becomes active.

### Fixed
- Invisible formatting characters in app names (such as WhatsApp's left-to-right mark) no longer
  leak into destination folder names.
- A failed move no longer leaves empty folders in the destination.
- Folders with the same name at different depths (e.g. `Riot Client` and `Riot Games/Riot Client`)
  no longer collide in the destination: the destination now mirrors the path relative to its root.

## [0.1.0] - 2026-11-27

### Added
- Menu bar app that moves app data (Application Support, home dot-folders and manual folders) to a
  chosen destination and replaces it with symbolic links.
- Restore action that moves data back and removes the link.
- Notifications for newly installed apps, with a pending list processed when the app quits.
- Open at login.
- Localizations: English, Spanish, Brazilian Portuguese, French and German.
- Liquid Glass–style app icon with light and dark variants and SVG layers for Icon Composer.
- `--self-test` and `--scan` developer commands.

[Unreleased]: https://github.com/vcalderondev/macos-auto-symlink/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/vcalderondev/macos-auto-symlink/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/vcalderondev/macos-auto-symlink/releases/tag/v0.1.0
