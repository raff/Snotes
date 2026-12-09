# Snotes — roadmap

v1 is defined in [DESIGN.md](DESIGN.md). Order after v1 is a proposal.

## Plan, in order

1. ~~Regular expression search~~ (done)
2. ~~Export a note as PDF or HTML~~ (done)
3. ~~Verify between two Macs~~ (done)
4. ~~Signed and notarized builds~~ (done: `make release`)
5. Markdown (see v4)
6. ~~Syntax highlighting, for the occasional snippet~~ (done in Markdown notes:
   fenced code blocks are colored in the preview. Coloring text in the editor
   itself is only a maybe; see Nice to have)
7. App Store, which needs sandboxing (see Distribution, and Filters for a
   conflict)
8. ~~Pane colors and no-wrap mode~~ (done)
9. Maybe, with no iPad to use it on yet: the iPad app, then an iPhone app

## v1 — plain text

- [x] Skeleton app, iCloud Drive folder, note list
- [x] Editor, new note, autosave, save on quit, conflict copy on save
- [x] Rename, delete to Trash
- [x] Live external changes: update while the app is in front, iCloud conflict
      versions, follow renames
- [x] Load evicted iCloud files without blocking the window
- [x] Verify between two Macs: new files, edits, renames, deletes, conflicts
      and eviction all work. Seen once: after resolving a conflict by hand
      (copying the text over and deleting the conflict copy), a second "iCloud
      had two versions" notice appeared, and the other Mac took a few minutes
      to receive the edit. No text was lost; watch for a deleted conflict copy
      coming back.
- [x] Find/replace in note, search all notes

## Editor comforts

- [x] Theme setting: light, dark or follow the system
- [x] Status bar (line, column, character and word counts)
- [x] Font (fixed-width only) and tab width settings
- [x] Font list choice for plain notes: fixed-width only (the default) or all
      fonts, as a checkbox in Settings
- [x] Favorite notes at the top of the list, in the user's order

## Import

- [x] Drag a text file onto the sidebar or a note: it asks whether to copy or
      move it (⌥ held means copy, without asking). Any file whose content is
      text counts, whatever its extension; `.rtf` files must be valid RTF. One
      file at a time. Text dragged onto the sidebar becomes a new note, a rich one
      if it has styling (bold, a link, a color, a list...), otherwise in the
      default format; text dragged into a note is still inserted there.
- [x] File > Import… to copy a file in without dragging, and File > Export… to save
      a copy of a note's file outside the notes folder

## Search improvements

- [x] Step through matches across notes from the editor: after the last match in
      a note, move to the first match in the next result, and the reverse for
      previous. Today ⌘G stays within the open note, and changing notes means
      going back to the list. ⌘G and ⇧⌘G keep their meaning (within the note);
      the across-notes commands get their own shortcuts, ⌃⌘G and
      ⌃⇧⌘G.

## Later: editor comforts

- [x] Fixed shortcuts for each kind of note: ⌃⌘P plain, ⌃⌘R rich, ⌃⌘M
      Markdown, replacing ⇧⌘N and ⌥⌘N. ⌘N makes the kind chosen in Settings
- [x] Convert's choices are greyed out, in both menus, for a note that is not `.txt`,
      `.rtf` or `.md`
- [x] The Format menu and Paste and Match Style are greyed out unless the note
      is rich
- [x] A color for the panes around the note: title bar, sidebar and status bar
      (a color picker in Settings). The editor and preview keep the theme's
      colors

## v2 — rich text and rich paste

- [x] Per-note format: plain (`.txt`) or rich (`.rtf`; `.rtfd` once it has images)
      — `.rtf` files open as rich notes
- [x] "New Rich Note" command (⇧⌘N, since replaced by ⌃⌘R); default format setting in Settings,
      which flips the command to "New Plain Note"
- [x] Font, style, color and list controls: a Format menu and a format bar
      above the text (Bold, Italic, Underline, alignment including justify,
      bulleted and numbered lists with nesting, indent, links). Return
      continues a list and ends it on an empty item; Tab and Shift-Tab change
      the level. Links: ⌘K adds, ⌘-click opens (a plain click places the cursor), the menu removes.
      Making a list from lines that start with a typed "•", "-" or "1." removes
      those characters.
      Known gaps: a list started on the empty last line shows no bullet until
      text is typed; in a note with a table (which the system lays out with its
      older text engine, one that draws no list markers) lists are made of typed
      markers, with no nesting and with renumbering only when pressing Return.
- [x] Format bar: show which styles apply to the selection
- [x] Separate font settings for rich notes: font and size for new notes
      and text with no font of its own, with a checkbox to list only the fonts
      that come with macOS. A note's own fonts stay in the note.
- [x] Fonts missing on this Mac: the note is read-only, with a notice and
      "Edit Anyway", because saving would replace them with similar ones, on
      every Mac. A way to keep the original names would need a rewrite of how
      the RTF is read and written; only worth it if this gets in the way.
- [x] Rich paste in rich notes (the text view's own); "Paste and Match Style"
      (⌥⇧⌘V)
- [x] Convert between plain and rich (File menu; the original goes to the Trash;
      converting to plain warns that formatting will be lost)
- [x] Global search over rich note text
- [x] Icon in the list to tell rich notes from plain ones

Feasibility: `NSTextView` already reads RTF and HTML from the clipboard, so
copying from Word or a web page should keep fonts, styles, colors and simple
lists with little code. Tables, images, footnotes and complex layout may be
lossy. Test with real Word documents before promising any of those.

## v3 — more editor comforts

- [x] Line numbers (View > Show Line Numbers, plain and Markdown notes, off by
      default)
- [x] Optional no-wrap mode (View > Wrap Lines, plain and Markdown notes):
      long lines scroll sideways
- [x] Current line highlight (a setting, off by default)
- [x] Sidebar sort options (title, modified, created): View > Sort Notes By.
      Favorites stay first; dates put the newest first.

## v4 — Markdown

- [x] `.md` notes: File > New Markdown Note (⌥⌘N, since replaced by ⌃⌘M), File > Convert to; the `.md` is
      hidden in titles, with an "m" icon in the list. Edited as plain text for now.
- [x] Convert to... in the sidebar's right-click menu too, not only in the File
      menu
- [x] Preview, side by side, updating as you type and following the scroll
      position; ⌥⌘P, the View menu, or the toolbar button cycle through editor
      only, both, and preview only
- [x] Renderer: a web view with markdown-it, KaTeX and highlight.js bundled in
      the app (`Resources/Preview`), so it works offline. GitHub-style: tables,
      task lists, definition lists, footnotes, math, images, syntax-colored
      code, heading links. Raw HTML in a note is shown, but its scripts cannot
      run. Known gaps: images next to the note (relative paths) and plain
      `http://` images are not loaded.

- [x] In the preview: click a task's checkbox to check it off in the note, and a
      button on each code block to copy it

## iPad app (maybe; no iPad to try it on for now)

- [ ] Two-pane UI like the Mac app, reusing `SnotesCore`
- [ ] Pick the `Snotes` iCloud Drive folder once and remember it
- [ ] Editor based on `UITextView`, with its built-in find
- [ ] Porting notes: `SnotesCore` and the preview page (`Resources/Preview`) carry
      over. The AppKit parts need UIKit versions: the editor (`NSTextView`,
      the line-number ruler, `EditorPool`, the format bar), fonts and RTF
      conversion, the encode/decode window, Markdown export, the split view (`NSSplitView`; a SwiftUI divider would be
      portable), and the web view wrapper. On iPad, a toggle between edit and
      preview may suit better than side by side.
- [ ] Test change detection and downloading of evicted files

## Search and export

- [x] Regular expression search: the magnifier menu in the search field has a
      "Regular Expression" switch. Case is ignored (diacritics are not, in a
      pattern), `^` and `$` match at line ends, and a bad pattern says so.
      Search all notes only; the in-note Find bar is the system's.
- [x] Export a note: PDF and HTML, and Print (File menu). Plain notes print in a
      monospaced font; rich notes keep their formatting, and links in HTML.
- [x] A Markdown note is exported (HTML and PDF) and printed as its preview
      shows it, not as its source
- [x] Keyboard shortcuts for Export as PDF (⌥⌘E) and Export as HTML (⌥⇧⌘E)

## Viewing outside files

- [x] View a text, Markdown or RTF file read only (File > Open, the Finder, or a
      drop on the note's side), with Import to Notes; Snotes can be the default
      Markdown viewer
- [ ] Show pictures stored beside a viewed Markdown file
- [ ] Reload a viewed file when it changes on disk

## Distribution

- [x] Signed and notarized builds, so the app opens without warnings: `make release`
      (Developer ID, hardened runtime; needs the `snotes` notarytool keychain
      profile, see the Makefile)
- [ ] App Store, which needs sandboxing (the folder is chosen once and
      remembered, as planned for the iPad app)

## Nice to have

- [ ] If needed often: New from Clipboard makes a Markdown note, not a rich one,
      from simply formatted HTML (only code, links, bold, italic and lists), as
      copied from Slack. Today a link makes it rich, and converting that note
      loses the link. Colors, tables and images would still make a rich note.
      Slack's clipboard has HTML and plain text, no RTF.

- [ ] Syntax highlighting in the editor itself, for plain notes (probably chosen
      by the file extension). Maybe not needed: a snippet can go in a fenced code
      block in a Markdown note, and the preview colors it. Not a programmer's
      editor. Revisit if it is missed.

- [x] Encode or decode the selection (⌃⌘E) in a floating window: Base64 (and
      URL-safe), URL escapes, Unicode escapes, hex and JWT (decoding only), as
      text or a hexdump, with Copy and Replace; epoch timestamps (seconds or
      milliseconds) to dates, and dates back. A
      separate hexdump of files that are not text is not needed (decided).
- [x] In the same window: a number in
      decimal, hex, octal and binary
- [x] Evaluate arithmetic (Expression, in `SnotesCore`): "Result" in the
      window, and Edit > Evaluate Selection (⌃⌘=), which appends ` = value`
- [ ] Unit conversions as functions for the calculator (`Calculator.makeSymbols`);
      multi-line sums with variables
- [ ] Low priority, and may be dropped since filters can cover some of it:
      more for the window: gzip or zlib inside Base64 (shown unpacked), hashes
      (SHA-256, SHA-1, MD5), HTML entities, PEM certificates (subject, issuer,
      names, expiry). The rows of buttons are nearly full, so many more would
      need menus
- [ ] Maybe: show the decoder in a pane that follows the selection and can keep
      several results, if looking around binary data turns out to be common

## Filters

Run a command on the selection, such as a code formatter, `sort` or `jq`, so
that Snotes needs to know nothing about any language.

- [x] A filter is a name and a command, run by `/bin/sh` with the `PATH` of
      the user's shell (asked once, at launch). The command can be changed in
      the picker for one run, such as to give `jq` a selector; the picker then
      offers it as Last Command
- [ ] File types a filter is for
- [x] The selection, or the whole note if nothing is selected, is its input
- [x] The output replaces that text (undoable), or goes into a new note: two
      commands with their own shortcuts
- [x] An error or a time limit leaves the text untouched and shows the tool's
      message
- [x] Edit > Filter and the right-click menu
- [x] Defaults: sort, sort without duplicates, and Format JSON (`jq .`)
- [ ] Format Code, which picks an
      installed formatter (`gofmt`, `ruff`, `shfmt`, `prettier`,
      `swift-format`...) from the file type or a Markdown block's language
- [x] Settings: the list of filters, where users add their own
      and drag them into order
- [ ] Extra folders to find tools in, if the shell's `PATH` is not enough
- [x] Filters are kept on each Mac: they are commands that run with the user's
      permissions, and must not arrive by sync
- [x] Settings, filters included, can be exported to the notes folder and
      imported by hand; filters are shown for approval, with missing programs
      marked
- [x] The color picker's swatches go with the exported settings
- [x] Filters run only when asked, never on save or paste
- [x] Rich notes: replacing is greyed out, as it would lose formatting

Decided:

- Each of the two commands ("run filter", replacing or into a new note) opens a
  short list of filters to type into, with the last one used preselected, so
  that Return repeats it
- The new note is the same kind as the source and named after it. A rich note
  can send output to a new plain note
- Format Code in a Markdown note needs the selection to be within one code block;
  otherwise it is greyed out

Shortcuts: ⌃⌘K replaces the text, ⌥⌘K puts the output in a new note.

Sandboxing (App Store) conflicts with this: a sandboxed app cannot run the
user's installed tools. The exception macOS offers, `NSUserUnixTask`, runs
scripts the user puts in `~/Library/Application Scripts/<app id>/`; check how it
works before relying on it. One idea: a single script with two commands, one to
list the available filters (such as the formatters installed) and one to run a
filter by name.

## Ideas, unscheduled

- iPhone app

## Not planned

Decided against, to save asking again:

- Tabs or multiple windows
- Folders or tags (expected to keep fewer than 100 notes, which the list and
  search handle)
- A global hotkey for quick capture (would not be used)
- "Recently deleted": deleted notes go to the system Trash, where they can be
  restored
- Version history beyond the editor's own undo and redo
- Greying out a filter whose tool is not found: importing settings already warns
  of missing tools, and otherwise one goes missing only if it is removed later,
  when running the filter reports it
