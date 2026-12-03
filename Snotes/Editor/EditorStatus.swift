import Observation
import SnotesCore

/// What the status bar shows about one note's editor.
@MainActor
@Observable
final class EditorStatus {
    var position: TextPosition?
    var counts: TextCounts?
    /// Whether any text is selected, for the commands that need some.
    var hasSelection = false
    /// Goes up with every edit, for views that follow the text.
    var edits = 0
    /// Styles at the cursor, for rich notes.
    var format = FormatState()
}
