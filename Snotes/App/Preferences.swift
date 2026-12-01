import AppKit

/// Keys of the settings kept in the user defaults.
enum PreferenceKey {
    static let theme = "theme"
    static let fontFamily = "editorFontFamily"
    static let fontSize = "editorFontSize"
    static let tabWidth = "editorTabWidth"
    static let showsStatusBar = "showsStatusBar"
}

enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var name: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    static var saved: AppTheme {
        UserDefaults.standard.string(forKey: PreferenceKey.theme)
            .flatMap(AppTheme.init) ?? .system
    }

    /// Applies the theme to every window.
    @MainActor
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// How plain text is shown. None of it changes what is saved.
///
/// Only fixed-width fonts are offered, so that columns line up.
struct EditorStyle: Equatable {
    /// The font family meaning the system's monospaced font.
    static let systemMonospaced = ""
    static let fontSizes = 9.0...36.0
    static let tabWidths = 1...16
    static let defaultFontSize = 13.0
    static let defaultTabWidth = 8

    var fontFamily = systemMonospaced
    var fontSize = defaultFontSize
    /// In widths of a space.
    var tabWidth = defaultTabWidth

    var font: NSFont {
        let size = min(max(fontSize, Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
        let monospaced = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        guard fontFamily != Self.systemMonospaced else { return monospaced }
        // The chosen font may since have been removed from this Mac.
        return Self.fixedWidthFont(family: fontFamily, size: size) ?? monospaced
    }

    /// The installed families the editor can use, besides the system's.
    static func fixedWidthFamilies() -> [String] {
        NSFontManager.shared.availableFontFamilies.filter {
            !$0.hasPrefix(".") && fixedWidthFont(family: $0, size: defaultFontSize) != nil
        }
    }

    private static func fixedWidthFont(family: String, size: Double) -> NSFont? {
        let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
        return font?.isFixedPitch == true ? font : nil
    }

    /// The attributes of all text in an editor.
    var textAttributes: [NSAttributedString.Key: Any] {
        let font = font
        let columns = min(max(tabWidth, Self.tabWidths.lowerBound), Self.tabWidths.upperBound)
        let paragraph = NSMutableParagraphStyle()
        // With no fixed stops, tabs repeat at the interval along the whole line.
        paragraph.tabStops = []
        paragraph.defaultTabInterval =
            CGFloat(columns) * (" " as NSString).size(withAttributes: [.font: font]).width
        return [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.textColor]
    }
}
