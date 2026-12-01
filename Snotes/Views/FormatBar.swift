import AppKit
import SwiftUI

/// Buttons for the formatting commands of a rich note. They act on the note's
/// own text view, whatever has the keyboard.
struct FormatBar: View {
    let textView: () -> NSTextView?
    let state: FormatState

    var body: some View {
        HStack(spacing: 2) {
            button("bold", "Bold", on: state.bold) { $0.toggleTrait(.boldFontMask) }
            button("italic", "Italic", on: state.italic) { $0.toggleTrait(.italicFontMask) }
            button("underline", "Underline", on: state.underline) { $0.underline(nil) }
            divider
            button("text.alignleft", "Align Left", on: state.alignment == .left || state.alignment == .natural) { $0.align(.left) }
            button("text.aligncenter", "Center", on: state.alignment == .center) { $0.align(.center) }
            button("text.alignright", "Align Right", on: state.alignment == .right) { $0.align(.right) }
            button("text.justify", "Justify", on: state.alignment == .justified) { $0.align(.justified) }
            divider
            button("list.bullet", "Bulleted List", on: state.list == .bullets) { $0.toggleList(.disc) }
            button("list.number", "Numbered List", on: state.list == .numbers) { $0.toggleList(.decimal) }
            button("decrease.indent", "Decrease Indent") { $0.changeIndent(by: -1) }
            button("increase.indent", "Increase Indent") { $0.changeIndent(by: 1) }
            divider
            button("link", "Add Link…", on: state.hasLink) { $0.askForLink() }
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
        on isOn: Bool = false,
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
                .background(isOn ? Color.accentColor.opacity(0.3) : .clear, in: .rect(cornerRadius: 4))
                .accessibilityLabel(title)
                .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        .help(title)
    }
}
