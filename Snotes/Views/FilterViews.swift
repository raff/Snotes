import SnotesCore
import SwiftUI

/// Picks a filter: type to narrow the list, Up and Down to move through it.
/// The command can be changed before it runs, without changing the filter.
struct FilterPicker: View {
    let intoNewNote: Bool
    let run: (String) -> Void

    private let saved: [Filter]
    /// The saved filters, below the last command run if it was a changed one.
    private let filters: [Filter]
    /// The one run last, or its changed command, so that Return repeats it.
    private let preselected: Filter.ID?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selection: Filter.ID?
    @State private var command = ""
    @FocusState private var isTyping: Bool

    init(intoNewNote: Bool, run: @escaping (String) -> Void) {
        self.intoNewNote = intoNewNote
        self.run = run
        let saved = FilterSettings.filters
        var filters = saved
        let last = FilterSettings.last
        var preselected = saved.first { $0.id.uuidString == last?.id }
        if let last, preselected?.command != last.command {
            preselected = Filter(name: "Last Command", command: last.command)
            filters.insert(preselected!, at: 0)
        }
        self.saved = saved
        self.filters = filters
        self.preselected = preselected?.id ?? saved.first?.id
    }

    private var matches: [Filter] {
        query.isEmpty ? filters : filters.filter {
            $0.name.localizedStandardContains(query) || $0.command.localizedStandardContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(intoNewNote ? "Filter into New Note" : "Filter")
                .font(.headline)
            TextField("Find a filter", text: $query)
                .focused($isTyping)
                .onKeyPress(.upArrow) { move(-1) }
                .onKeyPress(.downArrow) { move(1) }
            List(matches, selection: $selection) { filter in
                HStack {
                    Text(filter.name)
                    Spacer()
                    Text(filter.command)
                        .font(.body.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(height: 180)
            .border(Color(nsColor: .separatorColor))
            TextField("Command", text: $command)
                .font(.body.monospaced())
                .autocorrectionDisabled()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Run") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(command.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding()
        .frame(width: 440)
        .onAppear {
            selection = preselected
            isTyping = true
        }
        .onChange(of: query) {
            if !matches.contains(where: { $0.id == selection }) { selection = matches.first?.id }
        }
        .onChange(of: selection) {
            if let filter = filters.first(where: { $0.id == selection }) { command = filter.command }
        }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let ids = matches.map(\.id)
        guard !ids.isEmpty else { return .handled }
        let current = ids.firstIndex { $0 == selection } ?? 0
        selection = ids[min(max(current + step, 0), ids.count - 1)]
        return .handled
    }

    private func submit() {
        // The default filters get new ids each time until the list is saved.
        FilterSettings.filters = saved
        FilterSettings.last = selection.map { ($0.uuidString, command) }
        run(command)
        dismiss()
    }
}

/// A filter being dragged to another place in the list. Plain data rather than
/// text, which a text field would take if it were dropped there.
private struct DraggedFilter: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .data)
    }
}

private extension View {
    /// A tooltip of AppKit's own: `help` shows none on a row of a List.
    func tooltip(_ text: String) -> some View {
        overlay(Tooltip(text: text)).accessibilityHint(text)
    }
}

private struct Tooltip: NSViewRepresentable {
    let text: String

    /// Clicks go through it, to what it lies on.
    private final class Clear: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView { Clear() }
    func updateNSView(_ view: NSView, context: Context) { view.toolTip = text }
}

/// The filters list in Settings.
struct FilterSettingsView: View {
    @State private var filters = FilterSettings.filters

    var body: some View {
        VStack(alignment: .leading) {
            // A List, not a Form: it shows where a dragged row will land. Only
            // the handle is dragged, not by `onMove`, which takes clicks meant
            // for the text fields.
            List {
                ForEach($filters) { $filter in
                    HStack {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.secondary)
                            .frame(height: 22)
                            .contentShape(Rectangle())
                            .tooltip("Drag to reorder")
                            .draggable(DraggedFilter(id: filter.id))
                        TextField("Name", text: $filter.name)
                            .frame(width: 150)
                        TextField("Command", text: $filter.command)
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                        Toggle("Run in Markdown preview", systemImage: "eye", isOn: Binding(
                            get: { filter.inPreview == true },
                            set: { filter.inPreview = $0 }
                        ))
                        .toggleStyle(.button)
                        .labelStyle(.iconOnly)
                        .tooltip("Let Markdown notes run this filter in the preview")
                        Button("Remove", systemImage: "minus.circle") {
                            filters.removeAll { $0.id == filter.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .tooltip("Remove this filter")
                    }
                    .labelsHidden()
                }
                .dropDestination(for: DraggedFilter.self) { dragged, offset in
                    guard let from = filters.firstIndex(where: { $0.id == dragged.first?.id }) else { return }
                    filters.move(fromOffsets: [from], toOffset: offset)
                }
            }
            HStack {
                Button("Add Filter") { filters.append(Filter(name: "", command: "")) }
                Spacer()
                Button("Restore Defaults") { filters = Filter.defaults }
            }
            // One line for each thing to know, so that it can be found.
            VStack(alignment: .leading, spacing: 6) {
                Text("A filter is a shell command, run by /bin/sh with the selection (or the whole note) as its input.")
                Text("It finds programs with your shell’s PATH. Aliases and shell functions are not available.")
                Text("\(Image(systemName: "eye")) lets a Markdown code block that starts with ```!name run the filter whenever it is shown.")
                Text("\(Image(systemName: "line.3.horizontal")) can be dragged to reorder.")
                Text("Filters stay on this Mac unless you export your settings.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .textFieldStyle(.roundedBorder)
        .padding()
        .frame(width: 520, height: 440)
        .onChange(of: filters) { FilterSettings.filters = filters }
        .onAppear { filters = FilterSettings.filters }
        .onReceive(NotificationCenter.default.publisher(for: .filtersImported)) { _ in
            filters = FilterSettings.filters
        }
    }
}
