import AppKit
import SnotesCore
import SwiftUI

struct SettingsView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(PreferenceKey.theme) private var theme = AppTheme.system
    @AppStorage(PreferenceKey.fontFamily) private var fontFamily = EditorStyle.systemMonospaced
    @AppStorage(PreferenceKey.fontSize) private var fontSize = EditorStyle.defaultFontSize
    @AppStorage(PreferenceKey.tabWidth) private var tabWidth = EditorStyle.defaultTabWidth
    @AppStorage(PreferenceKey.showsStatusBar) private var showsStatusBar = true
    @State private var fixedWidthFamilies: [String] = []

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(AppTheme.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show status bar", isOn: $showsStatusBar)
            }
            Section("Editor") {
                Picker("Font", selection: $fontFamily) {
                    Text("System Monospaced").tag(EditorStyle.systemMonospaced)
                    Divider()
                    ForEach(listedFamilies, id: \.self) { Text($0).tag($0) }
                }
                Stepper(value: $fontSize, in: EditorStyle.fontSizes, step: 1) {
                    LabeledContent("Font size", value: "\(Int(fontSize)) pt")
                }
                Stepper(value: $tabWidth, in: EditorStyle.tabWidths) {
                    LabeledContent("Tab width", value: "\(tabWidth) spaces")
                }
            }
            Section("Notes") {
                LabeledContent("Notes folder") {
                    Text(folderPath)
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
                Button("Choose Folder…") { store.chooseFolderWithPanel() }
                Text("Changing the folder does not move existing notes.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: theme) { theme.apply() }
        .task { fixedWidthFamilies = EditorStyle.fixedWidthFamilies() }
    }

    /// Includes the chosen font even when it is not installed, so that the
    /// picker can show it.
    private var listedFamilies: [String] {
        if fontFamily == EditorStyle.systemMonospaced || fixedWidthFamilies.contains(fontFamily) {
            return fixedWidthFamilies
        }
        return fixedWidthFamilies + [fontFamily]
    }

    private var folderPath: String {
        switch store.state {
        case .ready(let url), .missingFolder(let url): url.path(percentEncoded: false)
        default: "None"
        }
    }
}
