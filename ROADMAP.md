# Snotes — roadmap

v1 is defined in [DESIGN.md](DESIGN.md). Order after v1 is a proposal.

## v1 — plain text

- [x] Skeleton app, iCloud Drive folder, note list
- [x] Editor, new note, autosave, save on quit, conflict copy on save
- [x] Rename, delete to Trash
- [x] Live external changes: update while the app is in front, iCloud conflict
      versions, follow renames
- [x] Load evicted iCloud files without blocking the window
- [ ] Verify between two Macs: eviction, downloads, conflicts and renames
- [x] Find/replace in note, search all notes

## Editor comforts

- [x] Theme setting: light, dark or follow the system
- [x] Status bar (line, column, character and word counts)
- [x] Font (fixed-width only) and tab width settings
- [x] Font list choice for plain notes: fixed-width only (the default) or all
      fonts, as a checkbox in Settings
- [x] Favorite notes at the top of the list, in the user's order

## Search improvements

- [x] Step through matches across notes from the editor: after the last match in
      a note, move to the first match in the next result, and the reverse for
      previous. Today ⌘G stays within the open note, and changing notes means
      going back to the list. ⌘G and ⇧⌘G keep their meaning (within the note);
      the across-notes commands get their own shortcuts, ⌃⌘G and
      ⌃⇧⌘G.

## Later: editor comforts

- [ ] Choose the colors of the different panes (lower priority)

## v2 — rich text and rich paste

Built on the `rich-text` branch, not yet checked by eye: items marked (new) have
only had their core logic tested.

- [x] Per-note format: plain (`.txt`) or rich (`.rtf`; `.rtfd` once it has images)
      — `.rtf` files open as rich notes (new)
- [x] "New Rich Note" command (⇧⌘N) (new); default format setting in Settings
      (new), which flips the command to "New Plain Note"
- [~] Font, style, color and list controls: Bold, Italic, Underline, and the
      font and color panels in a Format menu (new); lists still to do
- [x] Separate font settings for rich notes (new): font and size for new notes
      and text with no font of its own, with a checkbox to list only the fonts
      that come with macOS. A note's own fonts stay in the note.
- [x] Fonts missing on this Mac (new): the note is read-only, with a notice and
      "Edit Anyway", because saving would replace them with similar ones, on
      every Mac. A way to keep the original names would need a rewrite of how
      the RTF is read and written; only worth it if this gets in the way.
- [x] Rich paste in rich notes (the text view's own); "Paste and Match Style"
      (⌥⇧⌘V) (new)
- [ ] Convert between plain and rich (warn that formatting will be lost)
- [x] Global search over rich note text (new)
- [x] Icon in the list to tell rich notes from plain ones (new)

Feasibility: `NSTextView` already reads RTF and HTML from the clipboard, so
copying from Word or a web page should keep fonts, styles, colors and simple
lists with little code. Tables, images, footnotes and complex layout may be
lossy. Test with real Word documents before promising any of those.

## v3 — more editor comforts

- [ ] Line numbers
- [ ] Soft wrap toggle — **undecided**: first settle whether it belongs in the
      basic editor and exactly how it should work. Lines always wrap today.
- [ ] Current line highlight
- [ ] Sidebar sort options (title, modified, created)

## v4 — Markdown

- [ ] `.md` notes
- [ ] Preview, toggled or side by side
- [ ] Choose a renderer (code blocks and tables need more than the built-in
      `AttributedString` Markdown support)

## iPad app (wanted, not yet scheduled)

- [ ] Two-pane UI like the Mac app, reusing `SnotesCore`
- [ ] Pick the `Snotes` iCloud Drive folder once and remember it
- [ ] Editor based on `UITextView`, with its built-in find
- [ ] Test change detection and downloading of evicted files

## Ideas, unscheduled

- Import existing text files by drag and drop
- Folders or tags
- Syntax highlighting for code snippets
- Regular expression search
- Tabs or multiple windows
- Global hotkey for quick capture
- "Recently deleted" and version history
- Export (PDF, HTML)
- iPhone app
- Signed and notarized builds; App Store (needs sandboxing)
