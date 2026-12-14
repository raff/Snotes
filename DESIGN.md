# Snotes — design

A macOS notes/snippets app: list of notes on the left, editor on the right.
No Save dialogs. Notes are ordinary files in iCloud Drive.

Status: **v1 implemented**, and since then rich text, Markdown with a preview,
export and import, encoding and decoding of text, regular-expression search and
signed builds (sections 7 to 10). The checklist and what is next are in [ROADMAP.md](ROADMAP.md).

Sections 1 to 6 describe v1, and are corrected where later work changed them.

## 1. Scope

In v1:

- Sidebar listing all notes; plain-text editor.
- New note (`Untitled {n}`), rename, delete (to Trash).
- Autosave while typing, on note switch, and on quit.
- Storage in iCloud Drive.
- Find/replace within a note.
- Search across all notes.

Not in v1: rich text, Markdown preview, line numbers, folders/tags, multiple
windows, iPad. v1 should not make any of these harder to add.

Added since: rich text, Markdown with a preview, line numbers, no-wrap mode,
encoding and decoding, export, import and printing (sections 7 to 9). Folders/tags and multiple windows are not
planned; an iPad app is a maybe.

"Sharing" means syncing between the owner's own Macs (and later an iPad), not
collaborating with other people.

## 2. UI

```
┌──────────────────────┬──────────────────────────────────────────┐
│ ● ● ●        [+]     │  Untitled 3              (click to edit) │
│ [Search all notes  ] ├──────────────────────────────────────────┤
│                      │ [Find ______ ] < >  Replace     (⌘F)     │
│  Shopping list       │                                          │
│  Untitled 1          │  text...                                 │
│  Untitled 2          │                                          │
│ ▌Untitled 3          │                                          │
│                      │                                          │
└──────────────────────┴──────────────────────────────────────────┘
```

| Action | How |
|---|---|
| New note | ⌘N or `+`. Selects the note, cursor in editor. ⌘N makes the kind chosen in Settings; ⌃⌘P, ⌃⌘R and ⌃⌘M make a plain, rich or Markdown note (section 7) |
| Convert | File > Convert to > Plain, Rich or Markdown Note, or the context menu (section 7) |
| Rename | Click the title in the top bar, which is the only title shown. Return in the sidebar, the context menu or File > Rename put the cursor there. Return applies, Esc cancels |
| Delete | ⌘⌫ with the sidebar focused, the context menu (which shows the shortcut) or File > Move to Trash. No confirmation |
| Favorite | ⌘D with the sidebar focused, the context menu or File > Add to Favorites |
| Reorder favorites | Drag, ⌃⌘↑ / ⌃⌘↓ with the sidebar focused, the context menu or the File menu |
| Find / replace | ⌘F / ⌥⌘F, ⌘G / ⇧⌘G for next / previous in the note |
| Step through search results | ⌃⌘G / ⌃⇧⌘G: next / previous match, moving on to the next note of the results (wrapping) when the open one has no more |
| Search all notes | ⇧⌘F focuses the sidebar field. ↑ ↓ move through results, Return goes to the match, Esc clears. A new note also clears it |
| Show in Finder | Context menu |
| Format (rich notes) | The Format menu and the format bar above the text (section 7) |
| Markdown preview | ⌥⌘P, the View menu, or the toolbar button cycle through editor only, both, and preview only (section 8) |
| Encode, decode | ⌃⌘E, Edit > Encode/Decode Selection… or right-click in the note (section 9) |
| Export, print | File > Export as PDF… (⌥⌘E), Export as HTML… (⌥⇧⌘E), Print… (⌘P) (section 9) |
| Import | File > Import… (⇧⌘I; copies), or drop a text file on the list (asks copy or move; ⌥ copies); drop text on the list for a new note |
| View an outside file | File > Open… (⌘O), the Finder, or drop it on the note's side; ⇧⌘W closes it |
| Export a copy | File > Export… (⇧⌘E) saves the note's file outside the notes folder (section 9) |

- There is no "open" or "closed" state (unlike BBEdit's open-documents list):
  every note in the folder is listed. The one exception is a viewed outside
  file (section 9), listed above them until closed.
- In light mode the sidebar is tinted grey, with a line a little apart from it
  before the editor, because the system's two backgrounds are hard to tell
  apart. A color picker in Settings tints the title bar, the sidebar and the status
  bar instead,
  the same in both themes, with light or dark text to suit it; the note itself
  keeps the theme's colors.
- Favorites come first, marked with a star, in the order the user gives them,
  with a line below them. The other notes are sorted by title by
  default, using Finder-style numeric order (`Untitled 9` before `Untitled 10`),
  or by date modified or created, newest first (View > Sort Notes By; the choice
  is remembered on each Mac). Search results follow the same order.
- Editor defaults: monospaced font, soft wrap on (View > Wrap Lines turns it off
  for plain and Markdown notes), and **smart quotes, smart dashes, auto-correct
  and text replacement off** so snippets are not altered.
- The app reopens on the last selected note, with cursor and scroll restored.

### Settings

Three tabs: General (the settings below up to the rich notes' font), Notes (new
notes' format, the notes folder, with a button that opens it in the Finder, and
the settings backup) and Filters (section 7).

| Setting | Choices | Default |
|---|---|---|
| Theme | System, light, dark. Applies to every window | System |
| Title bar, sidebar and status bar color | Default, or any color | Default |
| Status bar | Shown or hidden, also with View > Show/Hide Status Bar (⌘/) | Shown |
| Font | System monospaced or an installed fixed-width family (any family with Show all fonts) | System monospaced |
| Font size | 9–36 pt | 13 |
| Tab width | 1–16 widths of a space | 8 |
| Highlight current line | On or off | Off |
| Rich notes: font, size | For new rich notes and text with no font of its own; optionally only the fonts that come with macOS | System, 14 |
| New notes are | Plain text, rich text or Markdown | Plain text |

- Line numbers and line wrapping are in the View menu, not in Settings (View >
  Show Line Numbers, ⌃⌘L, off by default; View > Wrap Lines, ⌃⌘W, on). Both are
  for plain and Markdown notes.
- Settings are kept per Mac and apply to all notes at once. Font and tab width
  change only how text is shown, never the file.
- The plain-text editor offers fixed-width fonts only (unless Show all fonts is
  on), so that columns line up. A chosen font that is no longer installed falls
  back to the system one.
- The status bar shows the line and column of the cursor (the start of a
  selection), counting a tab as one column, and the characters and words in the
  note. Characters include spaces and line breaks. Counting runs in the
  background, so large notes stay responsive.

### Settings backup

Export Settings writes the settings, the View menu's choices, the sort order,
the filters and the color picker's swatches to a hidden file in the notes folder, `.snotes-settings.json`. There
is one such file; replacing it asks first. Settings are still per Mac: nothing
reads the file until Import Settings is chosen.

- Importing replaces the settings; one that was at its default when exported
  goes back to it. The notes folder, window layout, cursor positions and the
  last filter run are not included.
- If the filters differ, every command is shown before it is accepted, those
  naming a program the shell cannot find are marked, and the current filters can
  be kept. Finding the program names is a guess from the text; nothing in a
  command is run to check it.
- The swatches have no API, so the file macOS keeps them in
  (`~/Library/Colors/NSColorPanelSwatches.plist`) is copied whole, and only in
  the layout known to work. Every app with the color picker shares them, so
  import replaces them only if a box, off by default, is ticked. Apps already
  running keep the old ones until reopened.

## 3. Technology

| Choice | Reason |
|---|---|
| Swift, SwiftUI for the window and sidebar | Little code for a standard Mac layout |
| AppKit `NSTextView` for the editor | Find bar, undo, spell check, rich text and rich paste come built in. SwiftUI's `TextEditor` offers much less control |
| `WKWebView` for the Markdown preview | Math, GitHub-style tables, task lists and colored code need a real renderer. Foundation's Markdown parser lays nothing out, and macOS has no LaTeX engine (section 8) |
| AppKit `NSSplitView` for editor and preview | SwiftUI's `HSplitView` cannot set or report the divider's position (section 8) |
| Minimum macOS 14, universal binary | Modern SwiftUI; runs on Intel and Apple silicon |
| XcodeGen (`project.yml`) | Project file is generated and reviewable |
| Not sandboxed | Can use a normal iCloud Drive folder with no iCloud entitlement or provisioning. The App Store would need it (see the roadmap) |

No third-party Swift dependencies. The Markdown preview bundles JavaScript
libraries, listed in `THIRD-PARTY-NOTICES.md` (section 8).

## 4. Storage

Default folder: `iCloud Drive/Snotes`
(`~/Library/Mobile Documents/com~apple~CloudDocs/Snotes`). Changeable in
Settings. If iCloud Drive is unavailable on first launch, offer `~/Documents/Snotes`.
If the chosen folder later goes missing, show an error; never switch silently.

**One note = one file. The filename is the title, and `.txt`, `.rtf` and `.md` are omitted.**

```
Snotes/                      Shown as
  Shopping list.txt          Shopping list
  Untitled 1.txt             Untitled 1
  Meeting.rtf                Meeting
  Readme.md                  Readme
  overrides.js               overrides.js
  Makefile                   Makefile
```

- Every non-hidden file in the folder is listed, whatever its extension, and
  any that holds text is a note: source code, CSV, configuration files. Such a
  note is edited as plain text and shows its extension in the list.
  Subfolders are ignored.
- If `todo` and `todo.txt` both exist, the second is shown as `todo.txt`.

- No database, so notes stay readable in Finder, other editors and on iPhone
  via Files. The one exception to "only notes in the folder" is the list of
  favorites, below.
- Extension decides the format: `.rtf` is a rich note, `.md` a Markdown note,
  and anything else is plain text (sections 7 and 8). Markdown notes are edited
  as plain text.
- Plain and Markdown notes are UTF-8 only. Line endings and a byte order mark are preserved. A file that is
  not UTF-8 text (an image, for example), or is over 10 MB, is listed but cannot
  be edited, and is never rewritten.
- New note number = highest existing `Untitled N` + 1.
- Renaming renames the file. If the new title ends in an extension (a final dot
  followed by at least one letter and no spaces), it is used as typed; otherwise
  `.txt` is added (`.rtf` for a rich note, `.md` for a Markdown one). So `run.sh` stays `run.sh`, and `Plan v1.5` is saved as
  `Plan v1.5.txt`. A file that had no extension, such as `Makefile`, stays
  without one.
- `/` and `:` are replaced with `-`; leading dots are removed; empty titles are
  rejected; a title already in use (case-insensitive) gets a ` 2` suffix before
  the extension. Very long names are shortened to 200 bytes.
- Renaming and deleting save the note first, and do nothing if that fails.

### Favorites

Favorites are kept in a hidden file in the notes folder, `.snotes.json`, so that
iCloud carries them between Macs:

```json
{ "version": 1, "favorites": ["Shopping list.txt", "overrides.js"] }
```

- It lists filenames in order, and is created with the first favorite.
- Every change is applied to the file as it is at that moment, not to a copy
  read earlier.
- A rename in the app, or one noticed while it is open, keeps the note's place.
  A note renamed elsewhere while the app is closed stops being a favorite.
- A name whose file is missing is kept, since the favorites may reach a Mac
  before the note does. A new note, or one renamed to that name, does not
  inherit it. A file added by other means under that name does.
- A file that cannot be understood (damaged, or from a newer version) is never
  overwritten. An evicted one is downloaded in the background, and changes wait
  for it.
- Conflicting iCloud versions are combined, so a favorite removed on one Mac
  may come back.

### Alternatives considered

- **App iCloud container:** needed for a sandboxed Mac app to manage its own
  folder without asking, and gives better sync status. Not required for iPad
  (see below). Can be added later as a one-time folder move.
- **CloudKit / SwiftData:** better for per-record sync and in-app sharing, but
  notes become opaque and the work is much larger.

### iPad (later)

An iPad app can use the same folder: the user picks `Snotes` once in the system
folder picker and the app keeps a bookmark to it. How promptly external changes
are reported for such a folder needs testing before we rely on it.

## 5. Autosave and sync safety

This is the part that must not lose data.

**When to save** (only if changed):

- 1 s after typing stops, and at least every 5 s during continuous typing.
- Immediately on note switch, rename, window losing focus, system sleep and quit.

**How to save:** atomic write inside an `NSFileCoordinator` block. If a write
fails, keep the text in memory, show a warning, retry, and ask before quitting.

**External changes** (iCloud, another editor) are reported by an
`NSFilePresenter`, which hears coordinated writers such as iCloud, and by an
FSEvents stream, which also catches programs that do not coordinate. Reports are
gathered for a quarter second and then handled by one routine that compares the
open notes with the folder. It also runs when the app becomes active, and every
save re-checks the file immediately before writing.

| Situation | Result |
|---|---|
| File changed, no unsaved edits | Reload, keeping cursor position if possible |
| File changed, unsaved edits | Write local text to `Name (conflict YYYY-MM-DD HHmm).ext`, keeping the extension; load the disk version |
| iCloud reports conflict versions | Save each distinct one as a conflict note, then mark it resolved. One that cannot be read stays unresolved |
| File deleted, unsaved edits | Re-create it |
| File deleted, no unsaved edits | Remove from list |
| File renamed in the folder | Follow it, recognised by file identity, including unsaved edits |
| File evicted from this Mac | Open it in the background, showing "Downloading from iCloud…" |
| Newer version not yet downloaded, unsaved edits | Write local text to a conflict copy without waiting; leave the original alone |

Nothing is merged automatically and nothing is discarded. Saving never waits for
a download, so quitting does not either.

## 6. Search

- **Within a note:** `NSTextView`'s find bar with incremental highlighting.
  After choosing a search result, ⌘G finds the next match of the same text.
- **All notes:** case- and diacritic-insensitive match (or, with Regular
  Expression chosen in the search field's menu, a pattern: case-insensitive,
  `^` and `$` at line ends) of the whole query on
  title and body (text files, and the text of rich notes). The sidebar shows matches in list order with
  a one-line excerpt, and the first match is highlighted in the open note.
  The open note stays open even when it is not among the results.
- Files are read in the background and cached until their size or modification
  date changes. Unsaved edits are searched as typed.
- A file evicted from this Mac is not waited for: it is matched by title only,
  the sidebar says how many there are, and a download is requested so that a
  later search covers them.
- Every query scans all notes. Adequate for thousands of small notes; add an
  index only if it becomes slow.

## 7. Note formats and rich text

`NoteFormat` has three cases: plain text (`.txt`, and any extension nothing
else claims), rich text (`.rtf`) and Markdown (`.md`). Each note has one format,
given by its extension.

- **New notes.** ⌘N makes the kind chosen in Settings. The File menu also has
  one item for each kind, with a fixed shortcut: ⌃⌘P plain, ⌃⌘R rich, ⌃⌘M
  Markdown. (The setting replaced an earlier plain/rich yes/no, which still
  applies until a choice is made.)
- **Filters** (⌃⌘K replaces, ⌥⌘K makes a new note). The selection, or the whole
  note, is the input of a `/bin/sh` command. The shell's `PATH` is asked for
  once, from `$SHELL` as a login, interactive shell. A command is stopped after
  10 seconds or 20 MB of output; failure leaves the text alone. Replacing is
  greyed out in rich notes, and nothing is replaced if the text changed while
  the command ran. Filters are kept in the user defaults, in the order they are
  dragged into in Settings. They reach the notes folder only in a settings
  backup (section 2).
- **New from Clipboard** (⌃⌘V). RTF or HTML with styling makes a rich note, as a
  drop on the sidebar does. Other text makes a Markdown note if it looks like
  Markdown, else a plain one, whatever the setting says. Converting fixes a
  wrong guess.
- **Converting** (File > Convert to, or the sidebar's context menu) makes a new
  file in the other format, moves the original to the Trash, and keeps the
  note's place among the favorites. Its choices are greyed out for a file with
  another extension, such as `run.sh`, which says what the file is. Between plain and Markdown only the
  extension changes. From rich, formatting is lost, so it asks first, and lists
  are written out with typed markers.
- **Rich notes** are RTF files edited in an `NSTextView` in rich mode. A format
  bar and a Format menu offer bold, italic, underline, fonts, colors,
  alignment, bulleted and numbered lists with nesting, indent and links (⌘K
  adds one, ⌘-click opens it, since a plain click must place the cursor). Return
  continues a list and ends it on an empty item. Text with no color of its own
  follows the theme, and that color is left out of the saved file. Pasting
  keeps formatting (⌥⇧⌘V matches the style around it).
- **Menus.** The Format menu and Paste and Match Style are greyed out unless
  the selected note is rich.
- **Fonts a rich note uses that are not installed here:** the note opens
  read-only with a notice and "Edit Anyway", because saving would replace them
  with similar fonts, on every Mac.
- **Known gaps.** A list started on the last empty line shows no bullet until
  text is typed. A note with a table is laid out by the older text engine, which
  draws no list markers, so its lists are typed markers.

## 8. Markdown

A `.md` note is a plain-text note with a preview beside the editor. ⌥⌘P, the
View menu or the toolbar button cycle through editor only, both, and preview
only, for all Markdown notes at once; both is the default.

- **Rendering.** A `WKWebView` shows a page kept in the app's resources
  (`Resources/Preview`), served under its own URL scheme, `snotes-preview`, by
  `PreviewResources`. It uses markdown-it with task-list, definition-list and
  footnote and emoji plugins (names only, no emoticons), KaTeX for math, highlight.js for fenced code, and GitHub's
  stylesheet, so it follows the app's light or dark theme. The math rule takes
  `$…$` and `$$…$$` out before Markdown can change them (`\\` and `_` mean other
  things there); a `$` pair with spaces inside must look like TeX, so "$5 and
  $6" stays text. Headings get GitHub-style ids, so `#heading` links work.
- **Diagrams, music and filters.** A ```` ```mermaid ```` block is drawn by
  Mermaid and an ```` ```abc ```` block by abcjs, one picture for each tune, with
  no playback (it would fetch instrument sounds from the network). Each library
  is loaded when first needed. A ```` ```!name ```` block is the input of
  the filter of that name: output that is SVG is shown as a picture, other
  output as text. Only filters marked for the preview in Settings run, since
  showing a note is enough to run them; the note never supplies the command. A
  run is repeated only when its command or input changes. Errors are shown above
  the block's source. Export and print wait for both.
- **Line breaks.** A single newline inside a paragraph is a line break, as in a
  GitHub comment, and not a space as in strict CommonMark.
- **Safety.** Raw HTML in a note is shown, but a content security policy with a
  nonce made up for each web view lets only the app's own scripts run. Links open
  in the browser (those within the page are followed). Images load from `https`
  addresses; images next to the note (relative paths) and plain `http` ones do
  not.
- **Clicking in the preview.** Two things act, each through a message to the app.
  A fenced or indented code block has a copy button, shown under the pointer. A
  task's checkbox changes `[ ]` to `[x]` or back in the note, as an edit that
  Undo takes back (also while the preview has the keyboard); the preview stays
  where it is. A click is ignored if the text has changed since the preview was
  drawn. Export and print have neither.
- **Copying from the preview.** Every block carries the source lines it came
  from (`data-src`). ⌘C puts those lines, for every block the selection touches,
  on the clipboard as plain text, so a paste into a note gives Markdown, not
  the rendered words; the selection's HTML goes alongside it for rich-text apps.
  Whole blocks, never part of one: half a paragraph copies the paragraph.
- **Following the editor.** After an edit, the preview waits 0.15 s and then
  receives the whole text; the first time it does not wait. It scrolls to the
  same relative position as the editor.
- **Layout.** `MarkdownSplitView` holds the editor and the preview in an
  `NSSplitView`, with `MarkdownSplitCoordinator` looking after the divider. It
  starts at half the width, remembers where it was dragged (one proportion for
  all notes, saved only for a drag), keeps at least 200 pt for each pane, and
  keeps the proportions when the window is resized. It shows the editor, both,
  or the preview, cycled by one command. A hidden preview is taken out of the
  split view. A hidden editor stays in it, so that its position can still be
  restored, but takes no typing; a new note brings it back.
- **Libraries.** Copied unchanged into `Resources/Preview/lib` (versions in its
  README) so that nothing is fetched at run time. Their licenses are in
  `THIRD-PARTY-NOTICES.md`, which is also inside the app, with a short list in
  the About window (`Resources/Credits.html`). The KaTeX fonts are under the SIL
  Open Font License, not MIT.
- **Not done.** Relative images. With the preview alone, Find and search
  highlighting act on the hidden editor and are not seen.

## 9. Encode and decode, export, import and printing

- **Encode and decode** (any kind of note, with text selected). One floating
  window has a row of buttons for each. It offers the ways the selection decodes
  (`TextCoding`): JWT, hex, Base64 (standard or URL-safe), URL escapes and
  Unicode escapes, besides the numbers and timestamps below. Only those
  that succeed are listed. What the selection plainly is comes first, then what
  gives text. A short selection that only gives other bytes, such as an ordinary
  word read as Base64, is not preselected: the window shows the selection's own
  bytes. Results are text or a hexdump (the first 256 KB); the Text/Hex switch
  applies only to bytes that came out of the selection, not to dates, number
  bases or a token's claims. A JWT's signature is not checked. Copy takes
  what is shown. Replace uses what is selected in the result, or else all of it.
  Encoding is to Base64 (standard or URL-safe), URL escapes, Unicode escapes or
  hex. Everything is done locally, since tokens are sensitive.
- **Numbers.** A whole number (up to 64 bits; decimal, `0x`, `0o` or
  `0b`) is shown in all four bases.
- **Timestamps.** An all-digit selection is read as an epoch time, in seconds up
  to 11 digits and milliseconds from 12 to 14, and shown first, as a local or a
  UTC date (one line each, so that Replace stays clean). A date written year
  first (`2026-01-31`, with an optional time and zone; local if it names none)
  converts to epoch milliseconds if its time has a fraction of a second, and to
  seconds otherwise.
- **Export and print** (File menu; Print is ⌘P). A plain note is printed or
  saved as its text, in a monospaced font. A rich note keeps its formatting, and
  links in the HTML. Their pages are laid out with the older text engine, since
  only it draws tables, and are always black on white.
- **Markdown** comes out as the preview shows it, rendered by the preview's page
  in a web view that is never on screen (`MarkdownExport`). It always uses the
  light theme. The HTML is one file, with the styles and any math fonts inside
  it, and runs no scripts.
- **Viewing.** A file from outside the notes is shown read only in place of a
  note, and listed above the notes until another is opened, it is closed, or the
  app quits. Markdown is rendered as in the preview, but runs no filters, since
  the file may come from anyone. One file at a time.
- **Import.** Dropping a text file on the sidebar asks whether to copy
  or move it (⌥ copies without asking). Any file whose content is text counts,
  whatever its extension; an `.rtf` file must be valid RTF. One file at a time.
  Text dropped on the sidebar becomes a new note: rich if it has styling (bold, a
  link, a color, a list), otherwise in the chosen format. Text dropped into a
  note is inserted there. File > Import… copies a file chosen in a panel, with
  the same checks and no second dialog.
- **Export…** copies the note's file as it is, unsaved text saved into it first.
  The notes folder is refused as a destination, since it could overwrite a note.

## 10. Building and distribution

- The kinds of file the app opens are in `Resources/Info.plist`, merged into the
  generated one: it is a viewer for Markdown, and an alternate one for other
  text and RTF. Settings > General makes it the default for Markdown.
- `make` builds a universal app signed to run locally (ad hoc). `make release`
  signs with a Developer ID Application certificate and the hardened runtime,
  submits it to Apple's notary service, staples the ticket and zips the result.
  Xcode's debugging entitlement (`get-task-allow`) is switched off for it, since
  notarization rejects it.
- The signing identity and team come from the keychain and are written to
  `local.mk`, which is not in git (`make local.mk`). The notarization password is
  in a `notarytool` keychain profile, made once by hand; nothing secret is in the
  repository.
- An App Store version would need sandboxing, with the notes folder chosen once
  and remembered, as planned for the iPad app.

## 11. Structure

```
SnotesCore/          Swift package, shared with a future iPad app
  Sources/SnotesCore/  Note (and NoteFormat), NoteName, NoteFolder (listing),
                       FolderLocator, NoteStore (+Favorites), NoteDocument
                       (autosave, conflicts), SaveSchedule, NoteFile (coordinated
                       I/O), TextFileFormat, RichText, NoteSearch, TextSearch,
                       NoteTextCache, TextStatistics, TextCoding, FolderWatcher,
                       SettingsFile, ColorSwatches, Filter, FilterPrograms,
                       FileSystem, ConflictCopy, ConflictResolver, FavoritesFile
  Tests/
Snotes/              Mac app
  App/                 SnotesApp, AppDelegate (save on quit, focus loss, sleep),
                       NoteCommands (menus), Preferences, NoteExport, MarkdownExport,
                       NoteImport,
                       FolderPicker, SettingsTransfer
  Editor/              NoteEditor (one NSTextView per note), EditorPool,
                       EditorStatus, NoteTextView, RichFormatting,
                       NoteConversion, LineNumberRuler, PreviewResources
  Views/               ContentView, SidebarView, NoteDetailView, TitleField,
                       EditorView, FormatBar, CodingPanel, StatusBar, SearchField,
                       SettingsView, MarkdownPreview, MarkdownSplitView,
                       MarkdownSplitCoordinator, FileViewer
Resources/           Preview/ (the Markdown preview page and its libraries),
                     Credits.html (About window), Info.plist (file types)
scripts/              make-icon.swift (draws the app icon)
project.yml           XcodeGen project definition
Makefile              build, test, install, release
THIRD-PARTY-NOTICES.md  licenses of the bundled preview libraries
```

Rules that keep later features cheap:

1. `SnotesCore` imports no SwiftUI. Only `RichText`, which reads RTF, uses AppKit
   (or UIKit on iOS, through `canImport`). It is unit-tested against temporary
   folders.
2. All format-specific loading, saving and editor setup goes through
   `NoteFormat`: `plainText`, `richText` and `markdown`.
3. The editor holds text storage and an undo history **per note**, so switching
   notes never mixes undo stacks.

## 12. Build order (v1)

1. Skeleton app, folder setup, listing notes. Confirm iCloud Drive access
   (macOS may ask for permission once).
2. Editor, new note, autosave, flush on quit. Includes the check before each
   write, and conflict copies, so autosave is safe from the start.
3. Rename and delete.
4. Live external changes: `NSFileCoordinator` presenter, iCloud conflict
   versions, renames, and loading evicted files without blocking the window.
5. Find bar and global search.

## 13. Testing

- Unit: naming, title sanitising, collisions, save timing, every row of the
  conflict table, search matching, note formats and conversion between them,
  encoding and decoding.
- The Markdown preview page and the split view are checked by hand: rendering a
  sample document (tables, task lists, math, code, definition lists, images),
  dragging the divider, cycling through editor, both and preview.
- Manual: type then quit immediately; edit the same note on two Macs while one
  is offline; edit a file in another editor while it is open; evict a file with
  "Remove Download" and open and search it.

## 14. Decisions

| Date | Decision |
|---|---|
| 2026-11-30 | Sync is between own devices only |
| 2026-11-30 | Line numbers are not in v1 |
| 2026-11-30 | iPad is wanted later, with a similar two-pane UI; not in v1. iPhone is not a priority |
| 2026-12-01 | Favorites can be reordered and sync between Macs through a hidden file; other notes stay sorted by title |
| 2026-12-01 | Rich notes are `.rtf` files, one format per note, changed only by an explicit Convert. Plain and Markdown differ only by extension |
| 2026-12-01 | Markdown notes are `.md` files edited as plain text. The preview is a web view with bundled markdown-it, KaTeX and highlight.js: Foundation's parser has no task lists, definition lists or math, and macOS has no LaTeX renderer. GitHub-flavored Markdown is the target, including for pasting into Confluence and Jira |
| 2026-12-01 | A newline inside a Markdown paragraph is a line break in the preview |
| 2026-12-01 | Editor and preview sit in an AppKit `NSSplitView`; SwiftUI's `HSplitView` cannot set or report the divider. One remembered proportion for all notes |
| 2026-12-01 | Releases are signed with Developer ID and notarized by `make release`. Nothing secret is in the repository |
| 2026-12-01 | Bundled libraries come with their licenses (`THIRD-PARTY-NOTICES.md`, also in the app and the About window) |
| 2026-12-02 | A Markdown note is exported and printed as its preview shows it, always in the light theme |
| 2026-12-02 | Encode and decode share one floating window, not a pane: it is a quick look, and a pane would compete with the Markdown preview |
| 2026-12-02 | Line numbers and wrapping are View menu items, not settings |
| 2026-12-02 | One command cycles a Markdown note through editor, both and preview, rather than a button or menu item for each |
| 2026-12-03 | Settings can be exported to the notes folder and imported by hand, filters included once their commands are approved. They are not shared otherwise |
| 2026-12-04 | The preview can check off tasks and copy code. The note's text stays the only source, and the editor gets no controls of its own |
| 2026-12-04 | Closing the window leaves the app running, for quick visits: the Dock icon brings it back, ⌘Q quits. Commands that make or import a note reopen it |
| 2026-12-10 | Copying from the preview gives the Markdown of the blocks selected, not the rendered text, rather than a read-only editor beside an outside file's preview |
