import SnotesCore
import SwiftUI

struct SettingsView: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        Form {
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
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var folderPath: String {
        switch store.state {
        case .ready(let url), .missingFolder(let url): url.path(percentEncoded: false)
        default: "None"
        }
    }
}
