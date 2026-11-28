<p align="center">
  <img src="design/icon/AppIcon-light.png" width="160" alt="AutoSymlink icon">
</p>

<h1 align="center">AutoSymlink</h1>

<p align="center">
  Move your apps' data to another drive and leave symbolic links behind — automatically.<br>
  A native macOS menu bar app.
</p>

<p align="center">
  <a href="https://github.com/vcalderondev/macos-auto-symlink/actions/workflows/ci.yml"><img src="https://github.com/vcalderondev/macos-auto-symlink/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/vcalderondev/macos-auto-symlink/releases/latest"><img src="https://img.shields.io/github/v/release/vcalderondev/macos-auto-symlink" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

---

Apps keep growing data in `~/Library/Application Support` and in hidden folders in your home
directory (`~/.vscode`, `~/.docker`, …). AutoSymlink moves those folders to a location you choose —
typically an external or secondary drive — and replaces each one with a symbolic link, so the app
keeps working as if nothing changed.

## Features

- **Detects app data** for everything in `/Applications` and `~/Applications`:
  - `~/Library/Application Support/<app name or bundle ID>`, including vendor folders such as
    `Application Support/Google/Chrome`
  - `~/Library/Caches/<app name or bundle ID>` (and vendor folders)
  - the app's dot-folder in your home (`~/.<name>`)
  - any extra folder you add by hand
  - sandbox containers (`~/Library/Containers`, `~/Library/Group Containers`) are shown for
    reference but **never moved**: the App Sandbox checks the resolved path, so a sandboxed app
    whose container is a symlink to another drive can't read its own data
- **Move & Link** in one click; **Restore** puts everything back.
- **New app notifications** — when you install an app, AutoSymlink tells you it was detected and
  waits. As soon as the app creates data that can be moved, you get an offer with the number of
  folders and their size: **Move & Link** or **Not Now**.
- **Open apps** — data can only be moved while its app is closed. If the app is open, AutoSymlink
  offers to **quit it and move the data now** (the app still asks about unsaved changes) or to
  **move it when you quit it**.
- **Safe by design**
  - never touches an app while it is running;
  - across drives it copies first, sets the original aside, creates the link and only then deletes
    the original — any failure rolls everything back;
  - shows broken links when the destination drive is disconnected.
- Open at login, lives in the menu bar.
- Localized in English, Spanish, Brazilian Portuguese, French and German.

Data is organised in the destination as:

```
<destination>/
└── <App name>/
    ├── Application Support/<path inside Application Support>
    ├── Caches/<path inside Caches>
    ├── Home/<.folder>
    └── Other/<path relative to your home folder>
```

The full path is mirrored, so folders with the same name at different depths never collide —
for example `Application Support/Riot Client` and `Application Support/Riot Games/Riot Client`.

## Installation

Download `AutoSymlink-<version>.zip` from the [latest release](https://github.com/vcalderondev/macos-auto-symlink/releases/latest),
unzip it and move `AutoSymlink.app` to `/Applications`.

The app is ad-hoc signed (not notarized), so macOS blocks the first launch. Either right-click the
app → **Open**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/AutoSymlink.app
```

### Build from source

Only the Xcode Command Line Tools are required (Swift 5.9+).

```bash
git clone https://github.com/vcalderondev/macos-auto-symlink.git
cd macos-auto-symlink
./build.sh install
```

`./build.sh` alone produces `build/AutoSymlink.app` without installing it.

## Usage

1. Open AutoSymlink and **choose a destination folder** (e.g. on an external drive).
2. Expand an app to see its data folders, their size and status.
3. Click **Move & Link** (quit the app first, or it will be done when you quit it).
4. Allow notifications to be asked about newly installed apps. For the action buttons to always be
   visible, set AutoSymlink's notification style to **Alerts** in
   *System Settings → Notifications*.

### Folders blocked by macOS

Some apps' data is protected by macOS privacy controls (for example Chrome's profile in
`Application Support/Google/Chrome`). AutoSymlink shows these as **Blocked** with a button to open
*System Settings → Privacy & Security → Full Disk Access*. After adding AutoSymlink there, use
**Reopen AutoSymlink** — the permission only applies after a relaunch. macOS may keep some data
(such as browser profiles) blocked even with Full Disk Access; that data stays where it is.

Because builds are ad-hoc signed, macOS ties the permission to each specific build: after updating
AutoSymlink, remove it from the Full Disk Access list and add it again.

The app follows your system language. To pick a different one, use
*System Settings → General → Language & Region → Applications*.

> [!WARNING]
> If the destination drive is disconnected, linked apps won't find their data until you reconnect
> it. Don't move data of apps that must work without that drive.

## Development

```bash
./build.sh                                                        # build the .app
build/AutoSymlink.app/Contents/MacOS/AutoSymlink --self-test      # move/link/restore on temp folders
build/AutoSymlink.app/Contents/MacOS/AutoSymlink --self-test /Volumes/Other   # same, across drives
build/AutoSymlink.app/Contents/MacOS/AutoSymlink --scan           # list detected data, read-only
Tools/check-localizations.sh                                      # verify all languages are complete
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the project layout, conventions and release process.

## License

[MIT](LICENSE)
