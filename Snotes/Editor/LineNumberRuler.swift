import AppKit

/// Line numbers beside a text view, numbering lines as they are in the text
/// rather than as they wrap.
final class LineNumberRuler: NSRulerView {
    private var textView: NSTextView? { clientView as? NSTextView }
    var font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular) {
        didSet { needsDisplay = true }
    }

    init(textView: NSTextView, scrollView: NSScrollView) {
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 36
        // Otherwise the ruler's own edge line is drawn across the whole window.
        clipsToBounds = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(refresh), name: NSText.didChangeNotification, object: textView)
        center.addObserver(
            self,
            selector: #selector(refresh),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        scrollView.contentView.postsBoundsChangedNotifications = true
    }

    required init(coder: NSCoder) {
        fatalError("not made from a nib")
    }

    @objc private func refresh() {
        // Wide enough for the last number.
        let lines = (textView?.string as NSString?).map { $0.components(separatedBy: "\n").count } ?? 1
        let digits = max(2, String(lines).count)
        let width = ("0" as NSString).size(withAttributes: [.font: font]).width * CGFloat(digits) + 14
        if abs(width - ruleThickness) > 0.5 { ruleThickness = width.rounded(.up) }
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()

        // Only the text layout of the current system is handled; a note in the
        // older one (plain notes never are) shows no numbers.
        guard let textView, let layout = textView.textLayoutManager,
              let content = layout.textContentManager else { return }
        let text = textView.string as NSString
        let origin = textView.textContainerOrigin
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let top = textView.visibleRect.minY - origin.y
        let start = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(0, top)))?
            .rangeInElement.location ?? layout.documentRange.location
        // ponytail: counts the lines before the first visible one on every
        // draw; keep a running count if very long notes make scrolling slow.
        var number = 1 + (text as String).utf16.prefix(content.offset(from: layout.documentRange.location, to: start))
            .reduce(0) { $1 == 10 ? $0 + 1 : $0 }
        layout.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY + origin.y > textView.visibleRect.maxY { return false }
            // A fragment is a whole line of text; it carries a number once.
            if let first = fragment.textLineFragments.first {
                let line = first.typographicBounds
                let y = self.convert(NSPoint(x: 0, y: frame.minY + line.minY + origin.y), from: textView).y
                let label = String(number) as NSString
                let size = label.size(withAttributes: attributes)
                label.draw(
                    at: NSPoint(x: self.bounds.maxX - size.width - 6, y: y + (line.height - size.height) / 2),
                    withAttributes: attributes
                )
            }
            number += 1
            return true
        }
    }
}
