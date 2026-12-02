import AppKit

/// A split view whose divider shows up against two white panes.
final class DividedSplitView: NSSplitView {
    override var dividerColor: NSColor { NSColor.tertiaryLabelColor.withAlphaComponent(0.6) }
}

/// Looks after the divider between an editor and its preview: it starts at the
/// middle, and where the divider is put is remembered. The split view does the
/// rest, such as dragging it. With the preview hidden it is taken out of the
/// split view, so that no divider is left.
@MainActor
final class MarkdownSplitCoordinator: NSObject, NSSplitViewDelegate {
    static let fractionKey = "markdownPreviewFraction"
    private static let minimumWidth: CGFloat = 200

    let editorHost = NSView()
    var previewHost: NSView!
    weak var split: NSSplitView?
    private let defaults: UserDefaults
    private var isPlacing = false
    private var hasPlaced = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var isPreviewShown: Bool { previewHost.superview != nil }

    /// The preview's share of the width: half, until the divider is moved.
    private var fraction: CGFloat {
        let saved = defaults.double(forKey: Self.fractionKey)
        return saved > 0 && saved < 1 ? saved : 0.5
    }

    /// Puts the preview beside the editor, or takes it away.
    func setPreviewVisible(_ visible: Bool) {
        guard isPreviewShown != visible, let split else { return }
        // Moving things around here is not the user moving the divider.
        isPlacing = true
        if visible {
            split.addArrangedSubview(previewHost)
            // A change of the window's width goes to the editor.
            split.setHoldingPriority(NSLayoutConstraint.Priority(250), forSubviewAt: 0)
            split.setHoldingPriority(NSLayoutConstraint.Priority(260), forSubviewAt: 1)
        } else {
            split.removeArrangedSubview(previewHost)
            previewHost.removeFromSuperview()
        }
        // The editor takes the room, or gives it back.
        split.adjustSubviews()
        isPlacing = false
        if visible {
            split.layoutSubtreeIfNeeded()
            placeDivider()
        }
    }

    /// Puts the divider where the preview should start.
    private func placeDivider() {
        guard let split, split.bounds.width > 0, isPreviewShown else { return }
        hasPlaced = true
        let total = split.bounds.width - split.dividerThickness
        let preview = min(
            max((total * fraction).rounded(), Self.minimumWidth),
            max(total - Self.minimumWidth, Self.minimumWidth)
        )
        isPlacing = true
        split.setPosition(total - preview, ofDividerAt: 0)
        isPlacing = false
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard let split, !isPlacing, isPreviewShown else { return }
        if !hasPlaced {
            // The first time there is room to place it.
            if split.bounds.width > 0 {
                DispatchQueue.main.async { self.placeDivider() }
            }
            return
        }
        // Remember it when the divider was dragged, not moved by the layout.
        guard notification.userInfo?["NSSplitViewDividerIndex"] != nil,
              NSApp.currentEvent?.type == .leftMouseDragged else { return }
        let total = split.bounds.width - split.dividerThickness
        guard total > 0 else { return }
        defaults.set(Double(previewHost.frame.width / total), forKey: Self.fractionKey)
    }

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt index: Int) -> CGFloat {
        max(proposed, Self.minimumWidth)
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt index: Int) -> CGFloat {
        min(proposed, splitView.bounds.width - splitView.dividerThickness - Self.minimumWidth)
    }

    /// A few points either side of the line can be grabbed.
    func splitView(
        _ splitView: NSSplitView,
        effectiveRect proposedEffectiveRect: NSRect,
        forDrawnRect drawnRect: NSRect,
        ofDividerAt dividerIndex: Int
    ) -> NSRect {
        drawnRect.insetBy(dx: -4, dy: 0)
    }
}
