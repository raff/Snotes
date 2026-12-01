import AppKit
import SwiftUI

/// Buttons for the formatting commands of a rich note. They act on the note's
/// own text view, whatever has the keyboard.
struct FormatBar: View {
    let textView: () -> NSTextView?

    var body: some View {
        HStack(spacing: 2) {
            button("bold", "Bold") { $0.toggleTrait(.boldFontMask) }
            button("italic", "Italic") { $0.toggleTrait(.italicFontMask) }
            button("underline", "Underline") { $0.underline(nil) }
            divider
            button("text.alignleft", "Align Left") { $0.align(.left) }
            button("text.aligncenter", "Center") { $0.align(.center) }
            button("text.alignright", "Align Right") { $0.align(.right) }
            button("text.justify", "Justify") { $0.align(.justified) }
            divider
            button("list.bullet", "Bulleted List") { $0.toggleList(.disc) }
            button("list.number", "Numbered List") { $0.toggleList(.decimal) }
            button("decrease.indent", "Decrease Indent") { $0.changeIndent(by: -1) }
            button("increase.indent", "Increase Indent") { $0.changeIndent(by: 1) }
            divider
            button("link", "Add Link…") { $0.askForLink() }
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.bar)
    }

    private var divider: some View {
        Divider().frame(height: 16).padding(.horizontal, 4)
    }

    private func button(
        _ symbol: String,
        _ title: String,
        action: @escaping (NSTextView) -> Void
    ) -> some View {
        Button {
            guard let view = textView() else { return }
            action(view)
            // Back to typing, as the click did not take the keyboard away but
            // a panel might have.
            view.window?.makeFirstResponder(view)
        } label: {
            Image(systemName: symbol)
                .frame(width: 26, height: 22)
                .accessibilityLabel(title)
        }
        .help(title)
    }
}
