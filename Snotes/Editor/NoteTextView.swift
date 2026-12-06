import AppKit
import SnotesCore

/// The editor's text view. Adds a highlight behind the line with the cursor.
final class NoteTextView: NSTextView {
    var highlightsCurrentLine = false {
        didSet { if highlightsCurrentLine != oldValue { needsDisplay = true } }
    }

    /// A paragraph style to give the empty last paragraph once text is typed in
    /// it. The text system does not keep list styles in the typing attributes
    /// there.
    var pendingParagraphStyle: (location: Int, style: NSParagraphStyle)?

    override func setSelectedRange(_ range: NSRange, affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRange(range, affinity: affinity, stillSelecting: stillSelecting)
        if let pending = pendingParagraphStyle, pending.location != range.location {
            pendingParagraphStyle = nil
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let pending = pendingParagraphStyle
        pendingParagraphStyle = nil
        super.insertText(string, replacementRange: replacementRange)
        guard let pending, let storage = textStorage, pending.location < storage.length else { return }
        let paragraph = (self.string as NSString).paragraphRange(
            for: NSRange(location: pending.location, length: 0)
        )
        storage.addAttribute(.paragraphStyle, value: pending.style, range: paragraph)
    }

    // Hidden beside a Markdown preview shown alone, it takes no typing.
    override func becomeFirstResponder() -> Bool {
        !isHiddenOrHasHiddenAncestor && super.becomeFirstResponder()
    }

    // Showing the start of a line scrolls all the way left. Otherwise the
    // margin, and part of the first character, can be left under the line
    // numbers.
    override func scrollToVisible(_ rect: NSRect) -> Bool {
        var rect = rect
        if let padding = textContainer?.lineFragmentPadding,
           rect.minX <= textContainerInset.width + padding {
            rect.origin.x = 0
            rect.size.width = 1
        }
        return super.scrollToVisible(rect)
    }

    // A file dropped on a note becomes a note of its own, rather than being
    // inserted. Text dropped here still goes into the note.

    private func droppedFiles(_ sender: NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFiles(sender).isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFiles(sender).isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        droppedFiles(sender).isEmpty ? super.prepareForDragOperation(sender) : true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = droppedFiles(sender)
        guard !files.isEmpty else { return super.performDragOperation(sender) }
        NotificationCenter.default.post(
            name: .importFiles,
            object: nil,
            userInfo: ["urls": files, "copy": NSEvent.modifierFlags.contains(.option)]
        )
        return true
    }

    /// ⌘-click follows a link; a plain click places the cursor in it, so that
    /// its text can still be edited.
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command),
           let url = link(atWindowPoint: event.locationInWindow) {
            NSWorkspace.shared.open(url)
            return
        }
        super.mouseDown(with: event)
    }

    // The pointing hand shows only while ⌘ is down over a link, as that is
    // when a click opens it. Otherwise the pointer stays an I-beam.

    /// Whether ⌘ is down, as of the last event. The class-level flags can lag
    /// behind the event that is being handled.
    private var commandIsDown = false

    /// Rebuilt whenever ⌘ goes down or up (see `flagsChanged`), so that the hand
    /// appears and goes at once, without waiting for the mouse to move.
    override func resetCursorRects() {
        // Overlapping regions have no defined order, so while ⌘ is down the
        // I-beam region is left out and only the links have one.
        guard isRichText, commandIsDown, let storage = textStorage, let window else {
            addCursorRect(visibleRect, cursor: .iBeam)
            return
        }
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value != nil else { return }
            let screen = firstRect(forCharacterRange: range, actualRange: nil)
            let rect = convert(window.convertFromScreen(screen), from: nil).intersection(visibleRect)
            if !rect.isNull { addCursorRect(rect, cursor: .pointingHand) }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        commandIsDown = event.modifierFlags.contains(.command)
        updateCursor(atWindowPoint: event.locationInWindow, command: event.modifierFlags.contains(.command))
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(atWindowPoint: event.locationInWindow, command: event.modifierFlags.contains(.command))
    }

    /// Modifier keys go to the text view only once it has the keyboard, but
    /// ⌘ should work on a link before anything has been clicked. So the view
    /// listens to every key-modifier event while it is in a window.
    private var modifierMonitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor = modifierMonitor {
            NSEvent.removeMonitor(monitor)
            modifierMonitor = nil
        }
        guard window != nil else { return }
        modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.commandMayHaveChanged(event)
            return event
        }
    }

    private func commandMayHaveChanged(_ event: NSEvent) {
        guard let window, window.isKeyWindow else { return }
        let command = event.modifierFlags.contains(.command)
        guard command != commandIsDown else { return }
        commandIsDown = command
        window.invalidateCursorRects(for: self)
        // Also once this event is done, as the system may set a pointer of its
        // own after it.
        for delay in [0.0, 0.05] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let window = self.window, self.commandIsDown == command else { return }
                self.updateCursor(atWindowPoint: window.mouseLocationOutsideOfEventStream, command: command)
            }
        }
    }

    private func updateCursor(atWindowPoint point: NSPoint, command: Bool) {
        // Only over the text; the pointer elsewhere is not ours to change.
        guard visibleRect.contains(convert(point, from: nil)) else { return }
        let opensLink = command && link(atWindowPoint: point) != nil
        (opensLink ? NSCursor.pointingHand : NSCursor.iBeam).set()
    }

    /// The link under a point, if the point is on the link's text.
    private func link(atWindowPoint windowPoint: NSPoint) -> URL? {
        guard isRichText, let storage = textStorage, let window else { return nil }
        let point = convert(windowPoint, from: nil)
        guard visibleRect.contains(point) else { return nil }
        let index = characterIndexForInsertion(at: point)
        for candidate in [index, index - 1] where candidate >= 0 && candidate < storage.length {
            guard let value = storage.attribute(.link, at: candidate, effectiveRange: nil),
                  let url = Self.url(from: value)
            else { continue }
            let screen = firstRect(forCharacterRange: NSRange(location: candidate, length: 1), actualRange: nil)
            if convert(window.convertFromScreen(screen), from: nil).contains(point) { return url }
        }
        return nil
    }

    // MARK: Right-click menu

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let menu = super.menu(for: event) else { return nil }
        let action = #selector(encodeOrDecodeSelection(_:))
        guard !menu.items.contains(where: { $0.action == action }) else { return menu }
        let item = NSMenuItem(title: "Encode/Decode Selection…", action: action, keyEquivalent: "e")
        item.keyEquivalentModifierMask = [.command, .control]
        item.target = self
        // The system's items have icons; without one, the title is out of line.
        item.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)
        // After Cut, Copy and Paste, as a group of its own.
        let paste = menu.items.firstIndex { $0.action == #selector(NSText.paste(_:)) }
        let end = paste.flatMap { start in
            menu.items[start...].firstIndex { $0.isSeparatorItem }
        } ?? menu.items.count
        menu.insertItem(.separator(), at: end)
        menu.insertItem(item, at: end + 1)
        let filters = [
            ("Filter…", #selector(filterText(_:)), NSEvent.ModifierFlags.control),
            ("Filter into New Note…", #selector(filterTextIntoNewNote(_:)), .option),
        ]
        for (offset, (title, action, modifier)) in filters.enumerated() {
            let filter = NSMenuItem(title: title, action: action, keyEquivalent: "k")
            filter.keyEquivalentModifierMask = [.command, modifier]
            filter.target = self
            filter.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
            menu.insertItem(filter, at: end + 2 + offset)
        }
        return menu
    }

    @objc private func filterText(_ sender: Any?) {
        window?.makeFirstResponder(self)
        NotificationCenter.default.post(name: .runFilter, object: false)
    }

    @objc private func filterTextIntoNewNote(_ sender: Any?) {
        NotificationCenter.default.post(name: .runFilter, object: true)
    }

    /// Writes the value of the selection, or else of the line, after it: "2+2"
    /// becomes "2+2 = 4".
    @objc func evaluateSelection(_ sender: Any?) {
        guard isEditable else { return }
        let text = string as NSString
        var range = selectedRange()
        if range.length == 0 {
            range = text.lineRange(for: range)
            // Not the line break.
            while range.length > 0, text.character(at: NSMaxRange(range) - 1) == 0x0A { range.length -= 1 }
        }
        let expression = text.substring(with: range)
        guard let value = Calculator.evaluate(expression) else {
            NSSound.beep()
            return
        }
        let end = NSRange(location: NSMaxRange(range), length: 0)
        // After a sum that already ends in "=", only the value is missing.
        let trimmed = expression.trimmingCharacters(in: .whitespaces)
        insertText(trimmed.hasSuffix("=") ? " \(value)" : " = \(value)", replacementRange: end)
    }

    @objc private func encodeOrDecodeSelection(_ sender: Any?) {
        CodingPanel.show(selectionOf: self)
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(encodeOrDecodeSelection(_:)) { return selectedRange().length > 0 }
        if item.action == #selector(filterText(_:)) { return !isRichText && isEditable }
        if item.action == #selector(filterTextIntoNewNote(_:)) { return true }
        return super.validateUserInterfaceItem(item)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard highlightsCurrentLine, let window, selectedRange().length == 0 else { return }
        // Asking for the caret's rectangle works with either text layout engine.
        var caret = firstRect(forCharacterRange: selectedRange(), actualRange: nil)
        caret = convert(window.convertFromScreen(caret), from: nil)
        let line = NSRect(x: 0, y: caret.minY, width: bounds.width, height: caret.height)
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        line.intersection(rect).fill()
    }
}
