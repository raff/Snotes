import AppKit
import SnotesCore
import SwiftUI

struct SettingsView: View {
    @AppStorage(PreferenceKey.theme) private var theme = AppTheme.system
    @AppStorage(PreferenceKey.paneColor) private var paneColor = PaneTint.unset
    @AppStorage(PreferenceKey.fontFamily) private var fontFamily = EditorStyle.systemMonospaced
    @AppStorage(PreferenceKey.fontSize) private var fontSize = EditorStyle.defaultFontSize
    @AppStorage(PreferenceKey.tabWidth) private var tabWidth = EditorStyle.defaultTabWidth
    @AppStorage(PreferenceKey.allFonts) private var allFonts = false
    @AppStorage(PreferenceKey.highlightsCurrentLine) private var highlightsCurrentLine = false
    @AppStorage(PreferenceKey.showsStatusBar) private var showsStatusBar = true
    @AppStorage(PreferenceKey.richFontFamily) private var richFontFamily = EditorStyle.systemMonospaced
    @AppStorage(PreferenceKey.richFontSize) private var richFontSize = EditorStyle.defaultRichFontSize
    @AppStorage(PreferenceKey.richSystemFontsOnly) private var richSystemFontsOnly = false
    @State private var families: [String] = []
    @State private var richFamilies: [String] = []

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(AppTheme.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Title bar, sidebar and status bar color") {
                    Button("Default") { paneColor = PaneTint.unset }
                        .disabled(paneColor == PaneTint.unset)
                    ColorPicker("Title bar, sidebar and status bar color", selection: Binding(
                        get: { PaneTint(rgb: paneColor).picked },
                        set: {
                            var tint = PaneTint(rgb: paneColor)
                            tint.picked = $0
                            paneColor = tint.rgb
                        }
                    ), supportsOpacity: false)
                    .labelsHidden()
                }
                Toggle("Show status bar", isOn: $showsStatusBar)
            }
            Section("Editor") {
                Picker("Font", selection: $fontFamily) {
                    Text("System Monospaced").tag(EditorStyle.systemMonospaced)
                    Divider()
                    ForEach(listedFamilies, id: \.self) { Text($0).tag($0) }
                }
                Toggle("Show all fonts", isOn: $allFonts)
                Stepper(value: $fontSize, in: EditorStyle.fontSizes, step: 1) {
                    LabeledContent("Font size", value: "\(Int(fontSize)) pt")
                }
                Stepper(value: $tabWidth, in: EditorStyle.tabWidths) {
                    LabeledContent("Tab width", value: "\(tabWidth) spaces")
                }
                Toggle("Highlight current line", isOn: $highlightsCurrentLine)
            }
            Section("Files") {
                Button("Make Snotes the Default Markdown Viewer") {
                    Task { await FileViewer.becomeDefault() }
                }
            }
            Section("Rich notes") {
                Toggle("Only fonts that come with macOS", isOn: $richSystemFontsOnly)
                Picker("Font", selection: $richFontFamily) {
                    Text("System").tag(EditorStyle.systemMonospaced)
                    Divider()
                    ForEach(listedRichFamilies, id: \.self) { Text($0).tag($0) }
                }
                Stepper(value: $richFontSize, in: EditorStyle.fontSizes, step: 1) {
                    LabeledContent("Font size", value: "\(Int(richFontSize)) pt")
                }
                Text("For new rich notes, and text with no font of its own. Fonts that come with macOS are on every Mac, so a note that uses only them looks the same everywhere. The Fonts panel (⌘T) in a note lists all fonts.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: theme) { theme.apply() }
        .task(id: richSystemFontsOnly) {
            richFamilies = EditorStyle.richFamilies(systemOnly: richSystemFontsOnly)
        }
        .task(id: allFonts) {
            families = EditorStyle.families(allFonts: allFonts)
            // A proportional font cannot stay chosen once only fixed-width ones are offered.
            if !allFonts, fontFamily != EditorStyle.systemMonospaced,
               !EditorStyle.isFixedWidth(family: fontFamily) {
                fontFamily = EditorStyle.systemMonospaced
            }
        }
    }

    /// Includes the chosen font even when it is not installed, so that the
    /// picker can show it.
    private var listedFamilies: [String] {
        if fontFamily == EditorStyle.systemMonospaced || families.contains(fontFamily) {
            return families
        }
        return families + [fontFamily]
    }

    /// Includes the chosen font even when the filter or the Mac lacks it, so
    /// that the picker can show it.
    private var listedRichFamilies: [String] {
        if richFontFamily == EditorStyle.systemMonospaced || richFamilies.contains(richFontFamily) {
            return richFamilies
        }
        return richFamilies + [richFontFamily]
    }
}

/// The settings about notes as files, which are seldom changed.
struct NoteSettingsView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(PreferenceKey.newNotesAreRich) private var newNotesAreRich = false
    @AppStorage(PreferenceKey.newNoteFormat) private var newNoteFormat = ""
    /// What the notes folder holds from the last export, if anything.
    @State private var exported: String?
    @State private var isTransferring = false

    var body: some View {
        Form {
            Section {
                Picker("New notes are", selection: Binding(
                    get: { NoteFormat.chosen(setting: newNoteFormat, wasRich: newNotesAreRich) },
                    set: { newNoteFormat = $0.settingName }
                )) {
                    Text("Plain text").tag(NoteFormat.plainText)
                    Text("Rich text").tag(NoteFormat.richText)
                    Text("Markdown").tag(NoteFormat.markdown)
                }
                .pickerStyle(.segmented)
                LabeledContent("Notes folder") {
                    Text(folderPath)
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Choose Folder…") { store.chooseFolderWithPanel() }
                    Button("Open Folder") {
                        if let folder { NSWorkspace.shared.open(folder) }
                    }
                    .disabled(folder == nil)
                }
                Text("Changing the folder does not move existing notes.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Settings backup") {
                HStack {
                    Button("Export Settings…") {
                        transfer { await SettingsTransfer.export(to: $0) }
                    }
                    Button("Import Settings…") {
                        transfer { await SettingsTransfer.import(from: $0, store: store) }
                    }
                    .disabled(exported == nil)
                }
                .disabled(folder == nil || isTransferring)
                Text("Saves all settings, filters and color swatches included, in a hidden file in the notes folder. They change on a Mac only when you import them there.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let exported {
                    Text(exported)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: folder) { await findExport() }
        // It may have arrived from another Mac meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await findExport() }
        }
    }

    private var folder: URL? {
        if case .ready(let url) = store.state { url } else { nil }
    }

    private func transfer(_ action: @escaping @MainActor (URL) async -> Void) {
        guard let folder else { return }
        isTransferring = true
        Task {
            await action(folder)
            await findExport()
            isTransferring = false
        }
    }

    private func findExport() async {
        guard let folder, SettingsFile.exists(in: folder) else {
            exported = nil
            return
        }
        exported = if let file = try? await SettingsFile.read(in: folder) {
            "Last exported \(SettingsTransfer.origin(of: file))."
        } else {
            "The exported settings cannot be read."
        }
    }

    private var folderPath: String {
        switch store.state {
        case .ready(let url), .missingFolder(let url): url.path(percentEncoded: false)
        default: "None"
        }
    }
}
