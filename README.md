# Snotes

A small notes and snippets app for macOS: a list of notes on the left, an
editor on the right, and no Save dialogs. A note can be plain text, rich text or
Markdown, and is an ordinary file (`.txt`, `.rtf` or `.md`) in iCloud Drive.

**Status: working, still young.** Syncing between two Macs through iCloud Drive
has been tested, and release builds are signed and notarized. An iPad app is a
maybe; see the [roadmap](ROADMAP.md).

## Features

- Three kinds of note: plain text, rich text and Markdown. ⌘N makes a note of
  the kind chosen in Settings; ⌃⌘P, ⌃⌘R and ⌃⌘M make a plain, rich or Markdown
  one; ⌃⌘V (File > New from Clipboard) makes a note from the clipboard: rich if
  the text is formatted, else Markdown if it looks like it, else plain. A `.txt`, `.rtf` or `.md` note can be converted to another kind (File >
  Convert to, or right-click in the list)
- Autosave while typing, when switching notes and on quit
- Rename by editing the title in the top bar; ⌘⌫ in the list moves a note to
  the Trash
- Favorite notes stay on top (⌘D), in the order you choose: drag them or use
  ⌃⌘↑ and ⌃⌘↓
- Find and replace in a note (⌘F, ⌥⌘F) and search across all notes (⇧⌘F),
  optionally with a regular expression
- One file per note in `iCloud Drive/Snotes`, or a folder you choose in Settings
- Any text file is a note, not only the three kinds: source code, CSV,
  configuration files and so on open as plain text, keep their extension, and
  show it in the list. Only `.txt`, `.rtf` and `.md` are hidden
- Light, dark or system theme; a color of your choice for the title bar, sidebar and status bar; choice of fonts, size and tab width; optional
  current-line highlight; line numbers (⌃⌘L) and line wrapping (⌃⌘W); sort by
  title, modified or created
- Status bar with line, column, character and word counts (⌘/)
- Rich notes: fonts, styles, colors, alignment, nested lists and links, with a
  format bar; pasted text keeps its formatting (⌥⇧⌘V pastes as plain text)
- Markdown notes: a preview beside the editor that follows your typing and
  scrolling (⌥⌘P cycles between editor, both and preview). It renders
  GitHub-style Markdown: tables, task lists, footnotes, definition lists,
  images, math, syntax-colored code, `:emoji:` names, Mermaid diagrams and
  music in ABC notation (a code block marked `abc`). A code block marked `!name` shows the output of that filter (SVG as a picture),
  once you allow the filter to run there in Settings. Click a task's checkbox there to check
  it off in the note, and copy a code block with its button. Copying from the
  preview copies the Markdown of the blocks selected, so it pastes into a note
  as written (rich-text apps still get it as shown)
- Filters: run the selection, or the whole note, through a shell command such
  as `sort` or `jq` (⌃⌘K replaces the text, ⌥⌘K puts the output in a new note).
  Add your own, and drag them into order, in Settings
- Encode or decode the selection (⌃⌘E, the Edit menu or right-click): Base64,
  URL escapes, Unicode escapes, hex and JWT, as text or as a hexdump, and
  epoch timestamps to dates and back; show a number in other bases; work out
  a sum (⌃⌘= writes `= result` after the selection or line). Nothing leaves
  your Mac
- A calculator for the text of a note: `(1280 * 0.15) + 12`, functions such as
  `sqrt` and `ln`, and dates, as in `today() + 30` or `date("2026-12-25") -
  today()`. See [the calculator](CALCULATOR.md)
- Back up your settings, filters and color swatches included, to the notes folder, and import them
  on the same or another Mac (Settings > Notes). Nothing changes until you
  import, and filters are shown for you to approve
- Export a note as PDF (⌥⌘E) or HTML (⌥⇧⌘E), and print it; a Markdown note comes out as its
  preview shows it
- View a text or Markdown file from anywhere, read only, with File > Open (⌘O),
  from the Finder or by dropping it on the note, and import it with the button
  above it. It stays at the top of the list until you open another, close it
  (⇧⌘W, or right-click) or quit. Settings > General makes Snotes the default
  Markdown viewer. Filters do not run there, and pictures stored beside a file
  are not shown
- Copy a text file in with File > Import (⇧⌘I), or drag it onto the list; File >
  Export (⇧⌘E) saves a copy of a note's file somewhere else
- Text is never altered behind your back: no smart quotes, smart dashes or
  auto-correction
- Changes from other Macs or programs appear while the app is open
- Nothing is overwritten: if a note changes in two places, both versions are
  kept, one as a conflict copy

See the [roadmap](ROADMAP.md) for what is planned and the
[design notes](DESIGN.md) for how it works.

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
| `make release` | Builds with a Developer ID signature, notarizes and staples it, and zips it to `build/Snotes.zip` |
| `make clean` | Removes build output and the generated Xcode project |

Quit Snotes before installing. Use `make install INSTALL_DIR=~/Applications` to
install somewhere else.

`make`, `make run` and `make install` sign the app to run locally only: it is
meant to be built on the Mac that runs it, and macOS may ask for folder access
again after a rebuild.

### Release build

`make release` needs a Developer ID Application certificate in your keychain and
a notarization profile, made once with your own Apple ID and an app-specific
password:

```sh
xcrun notarytool store-credentials "snotes" --apple-id <you@example.com> --team-id <TEAMID>
make release
```

Your certificate and team are found in the keychain and written to `local.mk`,
which is not in git (`make local.mk` writes it by itself, and you can edit it).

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
| `SnotesCore/` | Swift package: notes, storage, autosave and text decoding, with no UI code |
| `Snotes/` | The Mac app (SwiftUI, with AppKit text views as the editors) |
| `Resources/Preview/` | The Markdown preview page, with its bundled libraries (see [notices](THIRD-PARTY-NOTICES.md)) |
| `Resources/Info.plist` | The kinds of file the app opens |
| `project.yml` | XcodeGen project definition |
| `Makefile` | Build, test and install commands |
| `scripts/` | The script that draws the app icon |

## License

[MIT](LICENSE). The libraries bundled for the Markdown preview have their own
licenses, in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
