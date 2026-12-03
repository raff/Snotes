import SwiftUI

/// The cursor position and size of the open note, below the editor.
struct StatusBar: View {
    let status: EditorStatus
    @AppStorage(PreferenceKey.paneColor) private var paneColor = PaneTint.unset
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 16) {
            if let position = status.position {
                Text(verbatim: "Line \(position.line), Column \(position.column)")
            }
            Spacer()
            if let counts = status.counts {
                Text("^[\(counts.characters) character](inflect: true)")
                Text("^[\(counts.words) word](inflect: true)")
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.primary)
        .lineLimit(1)
        // In line with the editor's text.
        .padding(.leading, 9)
        // Clear of the window's rounded corner.
        .padding(.trailing, 24)
        .padding(.vertical, 4)
        // The default tint is for the sidebar alone.
        // Not under the sidebar, where a background goes unless told otherwise.
        .background(
            paneColor == PaneTint.unset ? .clear : PaneTint(rgb: paneColor).color,
            ignoresSafeAreaEdges: []
        )
        .environment(\.colorScheme, PaneTint(rgb: paneColor).colorScheme(in: colorScheme))
        .overlay(alignment: .top) { Divider() }
    }
}
