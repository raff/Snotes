# Snotes

A small notes and snippets app for macOS: a list of notes on the left, a
plain-text editor on the right, and no Save dialogs. Notes are ordinary files in
iCloud Drive.

**Status: early development.** The first version's features are in place: create,
edit, search, rename and delete notes, and follow changes from iCloud. It has
had little use between real Macs so far.

## Features

- New note with ⌘N, named `Untitled {n}`
- Autosave while typing, when switching notes and on quit
- Rename by editing the title in the top bar; ⌘⌫ in the list moves a note to
  the Trash
- Favorite notes stay on top (⌘D), in the order you choose: drag them or use
  ⌃⌘↑ and ⌃⌘↓
- Find and replace in a note (⌘F, ⌥⌘F) and search across all notes (⇧⌘F)
- One file per note in `iCloud Drive/Snotes`, or a folder you choose in Settings
- Any file extension; only `.txt` is hidden in the note list
- Light, dark or system theme; choice of fixed-width font, size and tab width
- Status bar with line, column, character and word counts (⌘/)
- Text is never altered behind your back: no smart quotes, smart dashes or
  auto-correction
- Changes from other Macs or programs appear while the app is open
- Nothing is overwritten: if a note changes in two places, both versions are
  kept, one as a conflict copy

Rich text, Markdown preview and an iPad app are planned. See
the [roadmap](ROADMAP.md) and the [design notes](DESIGN.md).

## Requirements

- macOS 14 or later
- Xcode 16 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

Developed with Xcode 26.6 on macOS 26; older versions have not been tested.

## Build and install

```sh
git clone https://github.com/raff/Snotes.git
cd Snotes
make install      # builds, then copies Snotes.app to /Applications
```

| Command | Does |
|---|---|
| `make` | Builds a universal release app in `build/` |
| `make run` | Builds and opens it |
| `make install` | Builds and copies it to `/Applications` |
| `make test` | Runs the tests |
| `make icon` | Redraws the app icon from `scripts/make-icon.swift` |
| `make clean` | Removes build output and the generated Xcode project |

Quit Snotes before installing. Use `make install INSTALL_DIR=~/Applications` to
install somewhere else.

The app is signed to run locally only: it is meant to be built on the Mac that
runs it, and macOS may ask for folder access again after a rebuild.

## Development

The Xcode project is generated from `project.yml` and is not checked in.

```sh
make project
open Snotes.xcodeproj      # then press ⌘R
```

Run `make project` again after adding or removing source files.

To try the app against another folder without changing the saved setting:

```sh
open -n path/to/Snotes.app --args -notesFolderPath /path/to/folder
```

## Layout

| Path | Contents |
|---|---|
| `SnotesCore/` | Swift package: notes, storage and autosave, with no UI code |
| `Snotes/` | The Mac app (SwiftUI, with an AppKit text view as the editor) |
| `project.yml` | XcodeGen project definition |
| `Makefile` | Build, test and install commands |
| `scripts/` | The script that draws the app icon |

## License

[MIT](LICENSE)
