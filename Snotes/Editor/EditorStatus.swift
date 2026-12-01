import Observation
import SnotesCore

/// What the status bar shows about one note's editor.
@MainActor
@Observable
final class EditorStatus {
    var position: TextPosition?
    var counts: TextCounts?
    /// Styles at the cursor, for rich notes.
    var format = FormatState()
}
