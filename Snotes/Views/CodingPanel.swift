import AppKit
import SnotesCore
import SwiftUI

/// The floating window of Encode/Decode Selection. There is one, which shows
/// the selection as it was when the command was chosen.
@MainActor
final class CodingPanel: NSPanel {
    private static var shared: CodingPanel?

    static func show(selectionOf textView: NSTextView) {
        let range = textView.selectedRange()
        guard range.length > 0 else { return }
        let selection = (textView.string as NSString).substring(with: range)
        let panel = shared ?? CodingPanel()
        shared = panel
        let replace = { [weak textView, weak panel] (result: String) in
            // Only while the text that was selected is still there.
            guard let textView, textView.window != nil, textView.isEditable,
                  NSMaxRange(range) <= (textView.string as NSString).length,
                  (textView.string as NSString).substring(with: range) == selection
            else {
                NSSound.beep()
                return
            }
            textView.insertText(result, replacementRange: range)
            panel?.close()
        }
        let content = CodingView(input: selection, replace: replace)
            // A new selection starts afresh.
            .id(UUID())
        panel.contentView = NSHostingView(rootView: content)
        if !panel.isVisible { panel.center() }
        panel.makeKeyAndOrderFront(nil)
        // Once the menu that opened it has finished, which can give the keyboard
        // back to the note's window; Esc must work without a click here.
        DispatchQueue.main.async {
            if panel.isVisible { panel.makeKey() }
        }
    }

    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 380),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: true
        )
        title = "Encode/Decode"
        isFloatingPanel = true
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 740, height: 260)
    }

    /// Esc closes, even while the result has the keyboard.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            close()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private struct CodingView: View {
    /// What the result is of; one choice over both rows of buttons.
    private enum Choice: Hashable {
        /// Nil shows the selection's own bytes.
        case decode(TextCoding?)
        case encode(TextCoding)
        /// What the selection comes to as a sum.
        case evaluate
    }

    let input: String
    let replace: (String) -> Void

    private let decodings: [Decoding]
    /// The selection's value, if it is an expression.
    private let value: String?
    @State private var choice: Choice
    @State private var asHex: Bool
    /// For Replace to ask what is selected in the result.
    @State private var pane = ResultPane()

    init(input: String, replace: @escaping (String) -> Void) {
        self.input = input
        self.replace = replace
        let decodings = Decoding.all(of: input)
        self.decodings = decodings
        let value = Calculator.evaluate(input)
        self.value = value
        // A date is most likely wanted as a number.
        if let conversion = TextCoding.conversion(for: input) {
            _choice = State(initialValue: .encode(conversion))
            _asHex = State(initialValue: false)
        } else if value != nil {
            _choice = State(initialValue: .evaluate)
            _asHex = State(initialValue: false)
        } else {
            let first = Decoding.likeliest(of: decodings, for: input)
            _choice = State(initialValue: .decode(first?.coding))
            _asHex = State(initialValue: first?.text == nil)
        }
    }

    private var isDecoding: Bool {
        if case .decode = choice { true } else { false }
    }

    private var decoding: Decoding? {
        guard case .decode(let coding) = choice else { return nil }
        return decodings.first { $0.coding == coding }
    }

    /// The result as text, if it is text.
    private var text: String? {
        if case .encode(let coding) = choice { return coding.encode(input) }
        if case .evaluate = choice { return value }
        return decoding?.text
    }

    /// Whether the result is bytes that came out of the selection, to be seen
    /// as text or as hex. A date, number bases or a token's claims are
    /// written here, and their bytes mean nothing.
    private var canShowHex: Bool {
        guard case .decode(let coding?) = choice, text != nil else { return false }
        return [.base64, .base64URL, .hex, .url, .unicodeEscapes].contains(coding)
    }

    private var showsHex: Bool {
        isDecoding && (asHex || text == nil)
    }

    private var shown: String {
        showsHex ? Hexdump.text(of: decoding?.data ?? Data(input.utf8)) : text ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, verticalSpacing: 6) {
                GridRow {
                    Text("Decode as:").fixedSize()
                    choices("Decode as") {
                        ForEach(decodings) { Text($0.coding.name).tag(Choice.decode($0.coding)) }
                        Text("Raw Bytes").tag(Choice.decode(nil))
                    }
                }
                GridRow {
                    Text("Encode as:").fixedSize()
                    choices("Encode as") {
                        ForEach(TextCoding.forEncoding) { Text($0.name).tag(Choice.encode($0)) }
                    }
                }
                // A row of its own, only for a date or a sum: the ones above are full.
                let conversion = TextCoding.conversion(for: input)
                if conversion != nil || value != nil {
                    GridRow {
                        Text("Convert to:").fixedSize()
                        choices("Convert to") {
                            if let conversion { Text(conversion.name).tag(Choice.encode(conversion)) }
                            if value != nil { Text("Result").tag(Choice.evaluate) }
                        }
                    }
                }
            }
            .onChange(of: choice) { asHex = isDecoding && text == nil }

            ResultText(text: shown, wraps: !showsHex, pane: pane)
                .border(Color(nsColor: .separatorColor))

            HStack {
                Picker("View", selection: Binding(get: { showsHex }, set: { asHex = $0 })) {
                    Text("Text").tag(false)
                    Text("Hex").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .disabled(!canShowHex)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(shown, forType: .string)
                }
                Button("Replace") { replace(pane.selection ?? shown) }
                    .help("Replaces the text in the note with what is selected in the result, or else with all of it")
            }
        }
        .padding(12)
    }

    /// A row of buttons. None is lit while the choice is in the other row.
    private func choices(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        Picker(title, selection: $choice, content: content)
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
    }
}

/// The text view showing the result.
@MainActor
final class ResultPane {
    weak var view: NSTextView?

    /// Nil when nothing is selected.
    var selection: String? {
        guard let view, view.selectedRange().length > 0 else { return nil }
        return (view.string as NSString).substring(with: view.selectedRange())
    }
}

/// Read-only, selectable text in a fixed-width font.
private struct ResultText: NSViewRepresentable {
    let text: String
    let wraps: Bool
    let pane: ResultPane

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.isRichText = false
        view.usesFindBar = true
        view.textContainerInset = NSSize(width: 4, height: 6)
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let view = scroll.documentView as! NSTextView
        pane.view = view
        // Setting the same text again would lose the selection in it.
        guard view.string != text || view.font?.isFixedPitch != true else { return }
        // A hexdump's lines must not wrap.
        let endless = CGFloat.greatestFiniteMagnitude
        view.isHorizontallyResizable = !wraps
        view.maxSize = NSSize(width: endless, height: endless)
        view.textContainer?.widthTracksTextView = wraps
        view.textContainer?.size = NSSize(width: wraps ? scroll.contentSize.width : endless, height: endless)
        if wraps { view.frame.size.width = scroll.contentSize.width }
        view.string = text
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textColor = .textColor
        view.scroll(.zero)
    }
}
