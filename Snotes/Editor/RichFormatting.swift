import AppKit

/// Formatting commands for a rich text view. The menu and the format bar both
/// use them.
extension NSTextView {
    /// Indent of one list level, and of an indented paragraph.
    private static let indentStep: CGFloat = 36

    // MARK: Fonts

    /// Adds the trait to the selection, or removes it if the selection has it.
    func toggleTrait(_ trait: NSFontTraitMask) {
        let range = selectedRange()
        let font = range.length > 0
            ? textStorage?.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
            : typingAttributes[.font] as? NSFont
        let manager = NSFontManager.shared
        let item = NSMenuItem()
        item.tag = Int(trait.rawValue)
        if let font, manager.traits(of: font).contains(trait) {
            manager.removeFontTrait(item)
        } else {
            manager.addFontTrait(item)
        }
    }

    // MARK: Paragraphs

    func align(_ alignment: NSTextAlignment) {
        setAlignment(alignment, range: selectedParagraphs)
    }

    /// Makes the selected paragraphs a list, or takes them out of it if they
    /// already are one of this kind.
    func toggleList(_ format: NSTextList.MarkerFormat) {
        let isAlready = paragraphStyle(at: selectedParagraphs.location)?.textLists.last?
            .markerFormat == format
        // A list typed or imported as text ("•", "-", "1.") becomes a real one.
        if !isAlready { removeTypedMarkers() }
        // One list shared by all the paragraphs: each list numbers its own items.
        let list = NSTextList(markerFormat: format, options: 0)
        changeParagraphs { style in
            if isAlready {
                style.textLists = []
                style.firstLineHeadIndent = 0
                style.headIndent = 0
            } else {
                var lists = style.textLists
                if lists.isEmpty { lists = [list] } else { lists[lists.count - 1] = list }
                Self.setIndents(of: style, forLevel: lists.count)
                style.textLists = lists
            }
        }
    }

    /// Text at the start of a line that stands in for a list marker.
    private static let typedMarker = try! NSRegularExpression(
        pattern: #"^(?:[•◦▪▫●○‣⁃·]|[-*–]|\d{1,3}[.)])[ \t]+"#
    )

    /// Deletes typed markers from the selected paragraphs, and keeps them
    /// selected.
    private func removeTypedMarkers() {
        let text = string as NSString
        let range = selectedParagraphs
        var starts: [(location: Int, length: Int)] = []
        var location = range.location
        while location < NSMaxRange(range) {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            if let match = Self.typedMarker.firstMatch(
                in: string, options: .anchored, range: paragraph
            ) {
                starts.append((match.range.location, match.range.length))
            }
            location = max(NSMaxRange(paragraph), location + 1)
        }
        guard !starts.isEmpty else { return }
        // From the end, so earlier positions stay valid.
        for start in starts.reversed() {
            insertText("", replacementRange: NSRange(location: start.location, length: start.length))
        }
        let removed = starts.reduce(0) { $0 + $1.length }
        setSelectedRange(NSRange(location: range.location, length: max(0, range.length - removed)))
    }

    /// Moves the selected paragraphs one level in or out. In a list that means
    /// a nested or an outer list.
    func changeIndent(by direction: Int) {
        changeParagraphs { style in
            var lists = style.textLists
            if lists.isEmpty {
                let indent = max(0, style.headIndent + CGFloat(direction) * Self.indentStep)
                style.headIndent = indent
                style.firstLineHeadIndent = indent
            } else if direction > 0 {
                let outer = lists[lists.count - 1].markerFormat
                lists.append(NSTextList(markerFormat: Self.nestedFormat(of: outer), options: 0))
            } else {
                lists.removeLast()
            }
            if !lists.isEmpty || !style.textLists.isEmpty {
                Self.setIndents(of: style, forLevel: lists.count)
            }
            style.textLists = lists
        }
    }

    /// The list style of the paragraph with the cursor, if it is in a list.
    private var listStyleAtCursor: NSParagraphStyle? {
        guard selectedRange().length == 0 else { return nil }
        let pending = (self as? NoteTextView)?.pendingParagraphStyle
        let style = pending.flatMap { $0.location == selectedRange().location ? $0.style : nil }
            ?? paragraphStyle(at: selectedParagraphs.location)
        return style.flatMap { $0.textLists.isEmpty ? nil : $0 }
    }

    var isInList: Bool { listStyleAtCursor != nil }

    /// What Return does in a list: a new item, or, in an empty item, leaving
    /// the list. False when the cursor is not in a list.
    func continueList() -> Bool {
        guard let style = listStyleAtCursor, let storage = textStorage else { return false }
        let paragraph = selectedParagraphs
        let text = (string as NSString).substring(with: paragraph).trimmingCharacters(in: .newlines)
        if text.isEmpty {
            if paragraph.length == 0 {
                (self as? NoteTextView)?.pendingParagraphStyle = nil
                typingAttributes[.paragraphStyle] = NSParagraphStyle.default
            } else {
                changeIndent(by: -1)
            }
            return true
        }
        insertText("\n", replacementRange: selectedRange())
        let next = selectedParagraphs
        if next.length > 0 {
            storage.addAttribute(.paragraphStyle, value: style, range: next)
        } else {
            typingAttributes[.paragraphStyle] = style
            (self as? NoteTextView)?.pendingParagraphStyle = (next.location, style)
        }
        return true
    }

    private static func setIndents(of style: NSMutableParagraphStyle, forLevel level: Int) {
        let text = CGFloat(level) * indentStep
        style.headIndent = text
        style.firstLineHeadIndent = max(0, text - indentStep / 2)
    }

    /// Bullets change shape inside bullets; numbers stay numbers.
    private static func nestedFormat(of format: NSTextList.MarkerFormat) -> NSTextList.MarkerFormat {
        switch format {
        case .disc: .circle
        case .circle: .square
        case .square: .disc
        default: format
        }
    }

    private var selectedParagraphs: NSRange {
        (string as NSString).paragraphRange(for: selectedRange())
    }

    private func paragraphStyle(at location: Int) -> NSParagraphStyle? {
        guard let storage = textStorage, location < storage.length else {
            return typingAttributes[.paragraphStyle] as? NSParagraphStyle
        }
        return storage.attribute(.paragraphStyle, at: location, effectiveRange: nil)
            as? NSParagraphStyle
    }

    /// Edits the paragraph style of each selected paragraph, as one undoable
    /// change.
    private func changeParagraphs(_ edit: (NSMutableParagraphStyle) -> Void) {
        guard let storage = textStorage else { return }
        let range = selectedParagraphs
        guard range.length > 0 else {
            // An empty last paragraph has no text to carry the style.
            let style = (paragraphStyle(at: range.location)?.mutableCopy()
                as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            edit(style)
            typingAttributes[.paragraphStyle] = style
            (self as? NoteTextView)?.pendingParagraphStyle = (range.location, style)
            return
        }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        // Paragraphs can differ, so each keeps its own other settings.
        var location = range.location
        while location < NSMaxRange(range) {
            let paragraph = (string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
            let style = (paragraphStyle(at: location)?.mutableCopy()
                as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            edit(style)
            storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
            location = NSMaxRange(paragraph)
        }
        storage.endEditing()
        didChangeText()
    }

    // MARK: Links

    /// The link under the cursor or selection, and the text it covers.
    var linkAtSelection: (url: URL, range: NSRange)? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        let selected = selectedRange()
        // The cursor at the end of a link still counts as being in it.
        for location in [selected.location, selected.location - 1]
        where location >= 0 && location < storage.length {
            var range = NSRange()
            if let value = storage.attribute(.link, at: location, effectiveRange: &range),
               let url = Self.url(from: value) {
                return (url, range)
            }
        }
        return nil
    }

    /// Links the selection to `url`. With nothing selected, inserts the address
    /// itself as the link text.
    func setLink(_ url: URL) {
        var range = selectedRange()
        if let existing = linkAtSelection, range.length == 0 { range = existing.range }
        if range.length == 0 {
            let text = url.absoluteString
            guard shouldChangeText(in: range, replacementString: text) else { return }
            textStorage?.replaceCharacters(in: range, with: text)
            range.length = (text as NSString).length
        } else {
            guard shouldChangeText(in: range, replacementString: nil) else { return }
        }
        textStorage?.addAttribute(.link, value: url, range: range)
        didChangeText()
        setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
    }

    func removeLink() {
        var range = selectedRange()
        if range.length == 0 { range = linkAtSelection?.range ?? range }
        guard range.length > 0, shouldChangeText(in: range, replacementString: nil) else { return }
        textStorage?.removeAttribute(.link, range: range)
        didChangeText()
    }

    /// Reads what a user typed as an address; "example.com" becomes https.
    static func linkURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        if let url = URL(string: trimmed), url.scheme != nil { return url }
        return URL(string: "https://" + trimmed)
    }

    /// Asks for an address and links the selection to it.
    @MainActor
    func askForLink() {
        let alert = NSAlert()
        alert.messageText = "Add Link"
        alert.informativeText = "Web address or other link:"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.stringValue = linkAtSelection?.url.absoluteString ?? Self.addressOnPasteboard ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn,
              let url = Self.linkURL(from: field.stringValue)
        else { return }
        setLink(url)
    }

    private static var addressOnPasteboard: String? {
        guard let text = NSPasteboard.general.string(forType: .string),
              let url = linkURL(from: text), url.scheme?.hasPrefix("http") == true,
              text.contains(".")
        else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func openLinkAtSelection() {
        if let link = linkAtSelection { NSWorkspace.shared.open(link.url) }
    }

    static func url(from value: Any) -> URL? {
        (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
    }
}
