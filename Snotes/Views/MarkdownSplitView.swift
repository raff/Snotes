import AppKit
import SnotesCore
import SwiftUI

/// A Markdown note's editor with its preview beside it. Built in AppKit so that
/// the editor never moves when the preview comes and goes, and so that the
/// divider can start at the middle and remember where it was put.
struct MarkdownSplitView: NSViewRepresentable {
    let editors: EditorPool
    let document: NoteDocument
    let revision: Int
    let isLocked: Bool
    let style: EditorStyle
    let showsPreview: Bool

    func makeCoordinator() -> MarkdownSplitCoordinator { MarkdownSplitCoordinator() }

    func makeNSView(context: Context) -> NSSplitView {
        let coordinator = context.coordinator
        let split = DividedSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        split.delegate = coordinator
        coordinator.split = split
        let host = NSHostingView(rootView: preview)
        // The preview takes the room the divider gives it, not the one it asks for.
        host.sizingOptions = []
        coordinator.previewHost = host
        split.addArrangedSubview(coordinator.editorHost)
        split.addArrangedSubview(host)
        // A change of the window's width goes to the editor.
        split.setHoldingPriority(NSLayoutConstraint.Priority(250), forSubviewAt: 0)
        split.setHoldingPriority(NSLayoutConstraint.Priority(260), forSubviewAt: 1)
        return split
    }

    func updateNSView(_ split: NSSplitView, context: Context) {
        let coordinator = context.coordinator
        // The editor first, so that the preview finds its scroll view.
        editors.show(document, in: coordinator.editorHost, style: style, isLocked: isLocked)
        (coordinator.previewHost as? NSHostingView<MarkdownPreview>)?.rootView = preview
        coordinator.setPreviewVisible(showsPreview)
    }

    private var preview: MarkdownPreview {
        MarkdownPreview(editors: editors, document: document, fontSize: style.richFont.pointSize)
    }
}
