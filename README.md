# DataStock for Mac

DataStock is a native macOS app for keeping one parent folder or file synchronized with multiple child directories.

![DataStock window with private paths redacted](docs/datastock-window-redacted.png)

## Download

For users who only want the app, download the prebuilt archive:

[Download DataStock 0.1.0 for macOS](https://github.com/jieme54/DataStock-for-Mac/releases/download/v0.1.0/DataStock-0.1.0-macOS.zip)

Unzip the archive, move `DataStock.app` to `/Applications`, then open it. The app is ad-hoc signed but not notarized, so macOS may ask you to confirm the first launch from Finder with **Open**.

## Features

- Full synchronization: new files found in child directories are imported into the parent, then the parent becomes the source of truth for all child directories.
- Simple transfer: the parent folder or file is copied to the child directories without importing child-side changes first.
- Conflict preservation: if a newer child file conflicts with an existing parent file during full synchronization, DataStock keeps a copy with a `.conflit-YYYYMMDD-HHMMSS` suffix.
- Multiple destinations per parent source.
- Manual runs, scheduled runs, and optional launch at login.
- Menu bar integration.
- Localized interface with multiple language options.

## Requirements

- macOS 13 Ventura or later.
- Swift 5.9 or later to build from source.

## Build From Source

```bash
scripts/build_app.sh
open build/DataStock.app
```

The build script creates a release build, assembles `build/DataStock.app`, copies the app resources, and ad-hoc signs the bundle when `codesign` is available.

## App Data

DataStock stores its local settings here:

```text
~/Library/Application Support/DataStock/DataStock.json
```

## Project Structure

```text
Package.swift                 Swift Package manifest
Sources/DataStock/            macOS app source code
Resources/                    App icon, Info.plist, launch agent template
scripts/build_app.sh          Release app bundle build script
dist/                         Downloadable app archives
docs/                         README images and documentation assets
```

## License

DataStock is released under the [MIT License](LICENSE).
