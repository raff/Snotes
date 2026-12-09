import AppKit
import SnotesCore
import SwiftUI

/// Keys of the settings kept in the user defaults.
enum PreferenceKey {
    static let theme = "theme"
    static let paneColor = "paneColor"
    static let fontFamily = "editorFontFamily"
    static let fontSize = "editorFontSize"
    static let tabWidth = "editorTabWidth"
    static let allFonts = "editorAllFonts"
    static let highlightsCurrentLine = "editorHighlightsCurrentLine"
    static let showsStatusBar = "showsStatusBar"
    static let showsLineNumbers = "editorShowsLineNumbers"
    static let wrapsLines = "editorWrapsLines"
    /// Before Markdown, the choice was only whether new notes were rich.
    static let newNotesAreRich = "newNotesAreRich"
    static let newNoteFormat = "newNoteFormat"
    static let showsFormatBar = "showsFormatBar"
    static let markdownPanes = "markdownPanes"
    static let richFontFamily = "richFontFamily"
    static let richFontSize = "richFontSize"
    static let richSystemFontsOnly = "richSystemFontsOnly"
}

/// What a Markdown note shows, in the order they are cycled through.
enum MarkdownPanes: String {
    case editor, both, preview

    var next: Self {
        switch self {
        case .editor: .both
        case .both: .preview
        case .preview: .editor
        }
    }

    /// The command that shows this.
    var command: String {
        switch self {
        case .editor: "Show Editor Only"
        case .both: "Show Editor and Preview"
        case .preview: "Show Preview Only"
        }
    }
}

extension NoteFormat {
    /// How the format is named in the settings.
    var settingName: String {
        switch self {
        case .plainText: "plain"
        case .richText: "rich"
        case .markdown: "markdown"
        }
    }

    /// The format a setting names; the older yes/no choice stands in until one
    /// has been made.
    static func chosen(setting: String, wasRich: Bool) -> NoteFormat {
        allCases.first { $0.settingName == setting } ?? (wasRich ? .richText : .plainText)
    }

    /// The format of a note made with New Note.
    static var preferred: NoteFormat {
        let defaults = UserDefaults.standard
        return chosen(
            setting: defaults.string(forKey: PreferenceKey.newNoteFormat) ?? "",
            wasRich: defaults.bool(forKey: PreferenceKey.newNotesAreRich)
        )
    }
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

/// The color of the title bar, sidebar and status bar, as chosen in Settings. The same in
/// both themes; what is on it is drawn for a light or a dark background,
/// whichever it is.
struct PaneTint: Equatable {
    /// The value stored when no color has been chosen.
    static let unset = -1
    /// What the default looks like in light mode.
    private static let standardRGB = 0xEDEDED

    /// 0xRRGGBB, or `unset`.
    var rgb: Int

    var isDefault: Bool { rgb == Self.unset }

    /// The color scheme for what is drawn on the tint.
    func colorScheme(in theme: ColorScheme) -> ColorScheme {
        isDefault ? theme : prefersLightText(onRGB: rgb) ? .dark : .light
    }

    /// For text and icons that the title bar does not color by itself.
    func titleBarText(in theme: ColorScheme, active: ControlActiveState) -> Color {
        (colorScheme(in: theme) == .dark ? Color.white : .black)
            .opacity(active == .inactive ? 0.35 : 0.85)
    }

    var color: Color {
        guard isDefault else { return Color(nsColor: Self.nsColor(rgb)) }
        // Sets the note list apart from the editor in light mode, where both
        // are nearly white. Much darker would hide the grey selection of an
        // unfocused list. Dark mode is left to the system.
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? .clear : Self.nsColor(Self.standardRGB)
        })
    }

    /// For the color picker, which has no way to show "no color".
    var picked: Color {
        get { Color(nsColor: Self.nsColor(isDefault ? Self.standardRGB : rgb)) }
        set {
            guard let color = NSColor(newValue).usingColorSpace(.sRGB) else { return }
            func byte(_ channel: CGFloat) -> Int { Int((min(max(channel, 0), 1) * 255).rounded()) }
            rgb = byte(color.redComponent) << 16 | byte(color.greenComponent) << 8 | byte(color.blueComponent)
        }
    }

    private static func nsColor(_ rgb: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255,
            green: CGFloat(rgb >> 8 & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// How plain text is shown. None of it changes what is saved.
///
/// By default only fixed-width fonts are offered, so that columns line up.
/// These settings are for plain notes; rich notes will get their own.
struct EditorStyle: Equatable {
    /// The font family meaning the system's monospaced font.
    static let systemMonospaced = ""
    static let fontSizes = 9.0...36.0
    static let tabWidths = 1...16
    static let defaultFontSize = 13.0
    static let defaultRichFontSize = 14.0
    static let defaultTabWidth = 8

    var fontFamily = systemMonospaced
    var fontSize = defaultFontSize
    /// Whether any installed font may be used, not only fixed-width ones.
    var allFonts = false
    var highlightsCurrentLine = false
    var showsLineNumbers = false
    /// For plain and Markdown notes; rich notes always wrap.
    var wrapsLines = true
    /// For rich notes: the font of text that has none of its own, such as in a
    /// new note. "" means the system font.
    var richFontFamily = systemMonospaced
    var richFontSize = defaultRichFontSize
    /// In widths of a space.
    var tabWidth = defaultTabWidth

    var font: NSFont {
        let size = min(max(fontSize, Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
        let monospaced = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        guard fontFamily != Self.systemMonospaced else { return monospaced }
        // The chosen font may since have been removed from this Mac.
        return Self.font(family: fontFamily, size: size, allFonts: allFonts) ?? monospaced
    }

    var richFont: NSFont {
        let size = min(max(richFontSize, Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
        guard richFontFamily != Self.systemMonospaced else { return .systemFont(ofSize: size) }
        // The chosen font may since have been removed from this Mac.
        return NSFontManager.shared.font(withFamily: richFontFamily, traits: [], weight: 5, size: size)
            ?? .systemFont(ofSize: size)
    }

    /// The font for new rich notes and unstyled text, from the settings.
    static var savedRichFont: NSFont {
        let defaults = UserDefaults.standard
        return EditorStyle(
            richFontFamily: defaults.string(forKey: PreferenceKey.richFontFamily) ?? systemMonospaced,
            richFontSize: defaults.object(forKey: PreferenceKey.richFontSize) as? Double ?? defaultRichFontSize
        ).richFont
    }

    /// Families for rich notes. Those that ship with macOS are on every Mac, so
    /// a note using them looks the same on all of them.
    static func richFamilies(systemOnly: Bool) -> [String] {
        NSFontManager.shared.availableFontFamilies.filter {
            !$0.hasPrefix(".") && (!systemOnly || shipsWithMacOS(family: $0))
        }
    }

    private static func shipsWithMacOS(family: String) -> Bool {
        guard let member = NSFontManager.shared.availableMembers(ofFontFamily: family)?.first,
              let name = member.first as? String,
              let font = NSFont(name: name, size: defaultFontSize),
              let url = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL
        else { return false }
        // Not the optional fonts macOS can download, which live elsewhere.
        return url.path(percentEncoded: false).hasPrefix("/System/Library/Fonts/")
    }

    /// The installed families the editor can use, besides the system's.
    static func families(allFonts: Bool) -> [String] {
        NSFontManager.shared.availableFontFamilies.filter {
            !$0.hasPrefix(".") && font(family: $0, size: defaultFontSize, allFonts: allFonts) != nil
        }
    }

    static func isFixedWidth(family: String) -> Bool {
        font(family: family, size: defaultFontSize, allFonts: false) != nil
    }

    private static func font(family: String, size: Double, allFonts: Bool) -> NSFont? {
        let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
        return allFonts || font?.isFixedPitch == true ? font : nil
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
