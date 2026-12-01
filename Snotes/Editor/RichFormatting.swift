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
        if usesTypedMarkers {
            toggleTypedList(format)
            return
        }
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

    // MARK: Lists made of typed markers

    /// Notes containing tables are laid out by the older text system, which
    /// does not draw the markers of real lists. There a list is the marker
    /// typed in front of each line, as a document from another program has it.
    private var usesTypedMarkers: Bool { textLayoutManager == nil }

    /// The typed marker at the start of a paragraph: where it is, and its
    /// number for a numbered one.
    private func typedMarker(in paragraph: NSRange) -> (range: NSRange, number: Int?)? {
        guard let match = Self.typedMarker.firstMatch(in: string, options: .anchored, range: paragraph)
        else { return nil }
        let text = (string as NSString).substring(with: match.range)
        return (match.range, Int(text.prefix { $0.isNumber }))
    }

    private func toggleTypedList(_ format: NSTextList.MarkerFormat) {
        let wantsNumbers = format == .decimal
        let first = typedMarker(in: NSRange(location: selectedParagraphs.location, length: selectedParagraphs.length))
        let isAlready = first.map { ($0.number != nil) == wantsNumbers } ?? false
        removeTypedMarkers()
        changeParagraphs { style in
            style.textLists = []
            style.headIndent = isAlready ? 0 : Self.indentStep
            style.firstLineHeadIndent = isAlready ? 0 : Self.indentStep / 2
            style.tabStops = isAlready ? [] : [NSTextTab(textAlignment: .left, location: Self.indentStep)]
        }
        guard !isAlready else { return }
        let range = selectedParagraphs
        var starts: [Int] = []
        var location = range.location
        while location < NSMaxRange(range) {
            let paragraph = (string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
            // Blank lines are not items.
            if (string as NSString).substring(with: paragraph).trimmingCharacters(in: .newlines).isEmpty == false {
                starts.append(paragraph.location)
            }
            location = max(NSMaxRange(paragraph), location + 1)
        }
        // From the end, so earlier positions stay valid.
        for (index, start) in starts.enumerated().reversed() {
            insertMarker(wantsNumbers ? "\(index + 1).\t" : "•\t", at: start)
        }
    }

    /// Inserts marker text that looks like the text after it, but is neither a
    /// link nor struck through.
    private func insertMarker(_ marker: String, at location: Int) {
        var attributes = textStorage.flatMap { storage in
            location < storage.length ? storage.attributes(at: location, effectiveRange: nil) : nil
        } ?? typingAttributes
        if attributes[.link] != nil { attributes[.foregroundColor] = NSColor.textColor }
        for key in [NSAttributedString.Key.link, .underlineStyle, .strikethroughStyle, .backgroundColor] {
            attributes[key] = nil
        }
        insertText(
            NSAttributedString(string: marker, attributes: attributes),
            replacementRange: NSRange(location: location, length: 0)
        )
    }

    /// Return in a line that starts with a typed marker: the next line gets the
    /// next marker, or, if the line has only a marker, the list ends.
    private func continueTypedList() -> Bool {
        guard selectedRange().length == 0 else { return false }
        let paragraph = selectedParagraphs
        guard let marker = typedMarker(in: paragraph),
              selectedRange().location >= NSMaxRange(marker.range)
        else { return false }
        let rest = (string as NSString)
            .substring(with: NSRange(location: NSMaxRange(marker.range), length: paragraph.length - marker.range.length))
            .trimmingCharacters(in: .newlines)
        if rest.isEmpty {
            insertText("", replacementRange: marker.range)
            changeParagraphs { style in
                style.headIndent = 0
                style.firstLineHeadIndent = 0
                style.tabStops = []
            }
            // The items after it move up one.
            if let number = marker.number {
                renumberTypedList(from: NSMaxRange(selectedParagraphs), number: number)
            }
            return true
        }
        var next = (string as NSString).substring(with: marker.range)
        if let number = marker.number {
            next = next.replacingOccurrences(of: String(number), with: String(number + 1), options: .anchored)
        }
        insertText("\n", replacementRange: selectedRange())
        insertMarker(next, at: selectedRange().location)
        if let number = marker.number { renumberTypedList(from: selectedParagraphs.location, number: number + 1) }
        return true
    }

    /// Makes the numbered lines after a new one count on from it.
    private func renumberTypedList(from start: Int, number: Int) {
        let cursor = selectedRange()
        var location = start
        var expected = number
        while location < (string as NSString).length {
            let paragraph = (string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
            guard let marker = typedMarker(in: paragraph), let found = marker.number else { break }
            if found != expected {
                insertText(String(expected), replacementRange: NSRange(location: marker.range.location, length: String(found).count))
            }
            location = NSMaxRange((string as NSString).paragraphRange(for: NSRange(location: location, length: 0)))
            expected += 1
        }
        setSelectedRange(cursor)
    }

    /// The list style of the paragraph with the cursor, if it is in a list.
    private var listStyleAtCursor: NSParagraphStyle? {
        guard selectedRange().length == 0 else { return nil }
        let pending = (self as? NoteTextView)?.pendingParagraphStyle
        let style = pending.flatMap { $0.location == selectedRange().location ? $0.style : nil }
            ?? paragraphStyle(at: selectedParagraphs.location)
        return style.flatMap { $0.textLists.isEmpty ? nil : $0 }
    }

    var isInList: Bool {
        if listStyleAtCursor != nil { return true }
        return usesTypedMarkers && selectedRange().length == 0
            && typedMarker(in: selectedParagraphs).map { selectedRange().location >= NSMaxRange($0.range) } == true
    }

    /// What Return does in a list: a new item, or, in an empty item, leaving
    /// the list. False when the cursor is not in a list.
    func continueList() -> Bool {
        if usesTypedMarkers { return continueTypedList() }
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
        // "name@example.com" is an e-mail address, not a web page.
        if trimmed.contains("@"), !trimmed.contains("/") { return URL(string: "mailto:" + trimmed) }
        return URL(string: "https://" + trimmed)
    }

    /// Asks for an address and links the selection to it.
    @MainActor
    func askForLink() {
        let alert = NSAlert()
        alert.messageText = "Add Link"
        alert.informativeText = "Web address or other link:"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "https://example.com"
        // An existing link, or selected text that is itself an address.
        let selected = selectedRange().length > 0
            ? (string as NSString).substring(with: selectedRange()) : ""
        field.stringValue = linkAtSelection?.url.absoluteString ?? Self.addressLike(selected) ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn,
              let url = Self.linkURL(from: field.stringValue)
        else { return }
        setLink(url)
    }

    /// `text` if it is, as a whole, a web address, e-mail address or other link.
    private static func addressLike(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
              let match = detector.firstMatch(
                  in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)
              ),
              match.range.length == (trimmed as NSString).length
        else { return nil }
        return trimmed
    }

    func openLinkAtSelection() {
        if let link = linkAtSelection { NSWorkspace.shared.open(link.url) }
    }

    static func url(from value: Any) -> URL? {
        (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
    }

    // MARK: What applies at the selection

    /// The styles at the start of the selection, or those the next typed text
    /// will have, for the format bar to show.
    var formatState: FormatState {
        let selected = selectedRange()
        let attributes: [NSAttributedString.Key: Any]
        if selected.length > 0, let storage = textStorage, selected.location < storage.length {
            attributes = storage.attributes(at: selected.location, effectiveRange: nil)
        } else {
            attributes = typingAttributes
        }
        var state = FormatState()
        if let font = attributes[.font] as? NSFont {
            let traits = NSFontManager.shared.traits(of: font)
            state.bold = traits.contains(.boldFontMask)
            state.italic = traits.contains(.italicFontMask)
        }
        state.underline = (attributes[.underlineStyle] as? Int ?? 0) != 0
        let style = listStyleAtCursor ?? paragraphStyle(at: selectedParagraphs.location)
        state.alignment = style?.alignment ?? .natural
        switch style?.textLists.last?.markerFormat {
        case .some(.decimal): state.list = .numbers
        case .some: state.list = .bullets
        case .none:
            if usesTypedMarkers, let marker = typedMarker(in: selectedParagraphs) {
                state.list = marker.number == nil ? .bullets : .numbers
            }
        }
        state.hasLink = linkAtSelection != nil
        return state
    }
}

struct FormatState: Equatable {
    enum ListKind { case bullets, numbers }

    var bold = false
    var italic = false
    var underline = false
    var alignment = NSTextAlignment.natural
    var list: ListKind?
    var hasLink = false
}
