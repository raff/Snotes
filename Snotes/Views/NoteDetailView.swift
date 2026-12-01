import AppKit
import SnotesCore
import SwiftUI

struct NoteDetailView: View {
    @Environment(NoteStore.self) private var store
    let editors: EditorPool

    var body: some View {
        if let document = store.selectedDocument {
            VStack(spacing: 0) {
                NoticeBars(document: document)
                switch document.content {
                case .text:
                    EditorView(editors: editors, document: document, revision: document.revision)
                case .unavailable(let reason):
                    ContentUnavailableView {
                        Label("Cannot Edit This File", systemImage: "doc.questionmark")
                    } description: {
                        Text(reason)
                    } actions: {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([document.url])
                        }
                    }
                }
            }
            .navigationTitle(Note.title(forFilename: document.url.lastPathComponent))
        } else {
            ContentUnavailableView("No Note Selected", systemImage: "doc.text")
                .navigationTitle("Snotes")
        }
    }
}

private struct NoticeBars: View {
    let document: NoteDocument

    var body: some View {
        if let error = document.saveError {
            bar("Not saved. Retrying. \(error)", color: .red) {
                Button("Save Now") { document.save() }
            }
        }
        if let copy = document.conflictCopyName {
            bar(
                "This note changed elsewhere. Your version was saved as “\(copy)”.",
                color: .yellow
            ) {
                Button("OK") { document.conflictCopyName = nil }
            }
        }
    }

    private func bar(
        _ message: String,
        color: Color,
        @ViewBuilder action: () -> some View
    ) -> some View {
        HStack {
            Text(message).textSelection(.enabled)
            Spacer()
            action()
        }
        .padding(8)
        .background(color.opacity(0.25))
    }
}
