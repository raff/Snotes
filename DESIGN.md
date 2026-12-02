# Snotes — design (v1)

A macOS notes/snippets app: list of notes on the left, editor on the right.
No Save dialogs. Notes are ordinary files in iCloud Drive.

Status: **v1 implemented** (see the checklist in the roadmap). Later features are tracked in [ROADMAP.md](ROADMAP.md).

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
| New note | ⌘N or `+`. Selects the note, cursor in editor |
| Rename | Click the title in the top bar, which is the only title shown. Return in the sidebar, the context menu or File > Rename put the cursor there. Return applies, Esc cancels |
| Delete | ⌘⌫ with the sidebar focused, the context menu (which shows the shortcut) or File > Move to Trash. No confirmation |
| Favorite | ⌘D with the sidebar focused, the context menu or File > Add to Favorites |
| Reorder favorites | Drag, ⌃⌘↑ / ⌃⌘↓ with the sidebar focused, the context menu or the File menu |
| Find / replace | ⌘F / ⌥⌘F, ⌘G / ⇧⌘G for next / previous in the note |
| Step through search results | ⌃⌘G / ⌃⇧⌘G: next / previous match, moving on to the next note of the results (wrapping) when the open one has no more |
| Search all notes | ⇧⌘F focuses the sidebar field. ↑ ↓ move through results, Return goes to the match, Esc clears. A new note also clears it |
| Show in Finder | Context menu |
| Import | Drop a text file on the list or on a note (asks copy or move; ⌥ copies); drop text on the list for a new note |

- There is no "open" or "closed" state (unlike BBEdit's open-documents list):
  every note in the folder is listed.
- In light mode the sidebar is tinted grey, with a line a little apart from it
  before the editor, because the system's two backgrounds are hard to tell
  apart.
- Favorites come first, marked with a star, in the order the user gives them,
  with a line below them. The other notes are sorted by title by
  default, using Finder-style numeric order (`Untitled 9` before `Untitled 10`),
  or by date modified or created, newest first (View > Sort Notes By; the choice
  is remembered on each Mac). Search results follow the same order.
- Editor defaults: monospaced font, soft wrap on, and **smart quotes, smart
  dashes, auto-correct and text replacement off** so snippets are not altered.
- The app reopens on the last selected note, with cursor and scroll restored.

### Settings

| Setting | Choices | Default |
|---|---|---|
| Theme | System, light, dark. Applies to every window | System |
| Status bar | Shown or hidden, also with View > Show/Hide Status Bar (⌘/) | Shown |
| Font | System monospaced or an installed fixed-width family | System monospaced |
| Font size | 9–36 pt | 13 |
| Tab width | 1–16 widths of a space | 8 |

- Settings are kept per Mac and apply to all notes at once. Font and tab width
  change only how text is shown, never the file.
- The plain-text editor offers fixed-width fonts only, so that columns line up.
  A chosen font that is no longer installed falls back to the system one.
- The status bar shows the line and column of the cursor (the start of a
  selection), counting a tab as one column, and the characters and words in the
  note. Characters include spaces and line breaks. Counting runs in the
  background, so large notes stay responsive.

## 3. Technology

| Choice | Reason |
|---|---|
| Swift, SwiftUI for the window and sidebar | Little code for a standard Mac layout |
| AppKit `NSTextView` for the editor | Find bar, undo, spell check, and later rich text and rich paste come built in. SwiftUI's `TextEditor` offers much less control |
| Minimum macOS 14, universal binary | Modern SwiftUI; runs on Intel and Apple silicon |
| XcodeGen (`project.yml`) | Project file is generated and reviewable |
| Not sandboxed in v1 | Can use a normal iCloud Drive folder with no iCloud entitlement or provisioning |

No third-party dependencies.

## 4. Storage

Default folder: `iCloud Drive/Snotes`
(`~/Library/Mobile Documents/com~apple~CloudDocs/Snotes`). Changeable in
Settings. If iCloud Drive is unavailable on first launch, offer `~/Documents/Snotes`.
If the chosen folder later goes missing, show an error; never switch silently.

**One note = one file. The filename is the title, and `.txt` is omitted.**

```
Snotes/                      Shown as
  Shopping list.txt          Shopping list
  Untitled 1.txt             Untitled 1
  overrides.js               overrides.js
  Makefile                   Makefile
```

- Every non-hidden file in the folder is listed, whatever its extension.
  Subfolders are ignored.
- If `todo` and `todo.txt` both exist, the second is shown as `todo.txt`.

- No database, so notes stay readable in Finder, other editors and on iPhone
  via Files. The one exception to "only notes in the folder" is the list of
  favorites, below.
- Extension decides the format. In v1 everything is edited as plain text (an
  `.rtf` file shows its source); rich text and Markdown support come later.
- UTF-8 only. Line endings and a byte order mark are preserved. A file that is
  not UTF-8 text (an image, for example), or is over 10 MB, is listed but cannot
  be edited, and is never rewritten.
- New note number = highest existing `Untitled N` + 1.
- Renaming renames the file. If the new title ends in an extension (a final dot
  followed by at least one letter and no spaces), it is used as typed; otherwise
  `.txt` is added. So `run.sh` stays `run.sh`, and `Plan v1.5` is saved as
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
  title and body (text files only). The sidebar shows matches in list order with
  a one-line excerpt, and the first match is highlighted in the open note.
  The open note stays open even when it is not among the results.
- Files are read in the background and cached until their size or modification
  date changes. Unsaved edits are searched as typed.
- A file evicted from this Mac is not waited for: it is matched by title only,
  the sidebar says how many there are, and a download is requested so that a
  later search covers them.
- Every query scans all notes. Adequate for thousands of small notes; add an
  index only if it becomes slow.

## 7. Structure

```
SnotesCore/          Swift package, shared with a future iPad app
  Sources/SnotesCore/  Note, NoteName, NoteFolder (listing), FolderLocator, NoteStore,
                       NoteDocument (autosave, conflicts), SaveSchedule,
                       NoteFile (coordinated I/O), TextFileFormat,
                       NoteSearch, TextSearch, NoteTextCache, TextStatistics,
                       FolderWatcher, FileSystem, ConflictCopy, ConflictResolver,
                       FavoritesFile
  Tests/
Snotes/              Mac app
  App/                 SnotesApp, AppDelegate (save on quit, focus loss, sleep),
                       NoteCommands (menus), Preferences
  Editor/              NoteEditor (one NSTextView per note), EditorPool,
                       EditorStatus
  Views/               ContentView, SidebarView, NoteDetailView, TitleField,
                       EditorView, StatusBar, SearchField, SettingsView
scripts/              make-icon.swift (draws the app icon)
project.yml           XcodeGen project definition
Makefile              build, test, install
```

Rules that keep later features cheap:

1. `SnotesCore` imports neither SwiftUI, AppKit nor UIKit, and is unit-tested
   against temporary folders.
2. All format-specific loading, saving and editor setup goes through
   `NoteFormat`. v1 has one case, `plainText`.
3. The editor holds text storage and an undo history **per note**, so switching
   notes never mixes undo stacks.

## 8. Build order

1. Skeleton app, folder setup, listing notes. Confirm iCloud Drive access
   (macOS may ask for permission once).
2. Editor, new note, autosave, flush on quit. Includes the check before each
   write, and conflict copies, so autosave is safe from the start.
3. Rename and delete.
4. Live external changes: `NSFileCoordinator` presenter, iCloud conflict
   versions, renames, and loading evicted files without blocking the window.
5. Find bar and global search.

## 9. Testing

- Unit: naming, title sanitising, collisions, save timing, every row of the
  conflict table, search matching.
- Manual: type then quit immediately; edit the same note on two Macs while one
  is offline; edit a file in another editor while it is open; evict a file with
  "Remove Download" and open and search it.

## 10. Decisions

| Date | Decision |
|---|---|
| 2026-11-30 | Sync is between own devices only |
| 2026-11-30 | Line numbers are not in v1 |
| 2026-11-30 | iPad is wanted later, with a similar two-pane UI; not in v1. iPhone is not a priority |
| 2026-12-01 | Favorites can be reordered and sync between Macs through a hidden file; other notes stay sorted by title |
