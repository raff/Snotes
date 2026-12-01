import Foundation
import Observation

/// A note that matches a search.
public struct SearchHit: Identifiable, Equatable, Sendable {
    public let id: Note.ID
    public let title: String
    /// Nil when only the title matched.
    public let excerpt: Excerpt?
}

/// Search across the titles and text of all notes.
@MainActor
@Observable
public final class NoteSearch {
    public var query = "" {
        didSet { if query != oldValue { update() } }
    }

    /// Matches in the order of the note list.
    public private(set) var results: [SearchHit] = []
    public private(set) var isSearching = false
    /// Notes searched by title only, because they are not on this Mac.
    public private(set) var notDownloadedCount = 0

    /// True while the list should show results in place of all notes.
    public var isActive: Bool {
        !query.allSatisfy(\.isWhitespace)
    }

    @ObservationIgnored private(set) var task: Task<Void, Never>?
    private let store: NoteStore
    private let read: @Sendable (URL) async -> SearchableText

    public convenience init(store: NoteStore) {
        let cache = NoteTextCache()
        self.init(store: store, read: { await cache.text(of: $0) })
    }

    init(store: NoteStore, read: @escaping @Sendable (URL) async -> SearchableText) {
        self.store = store
        self.read = read
    }

    /// Searches again. Call when the list of notes changes.
    public func update() {
        task?.cancel()
        guard isActive else {
            results = []
            notDownloadedCount = 0
            isSearching = false
            return
        }
        isSearching = true
        let query = query
        let notes = store.notes
        // Unsaved edits are newer than the files.
        let unsaved = store.unsavedTexts
        task = Task { [weak self, read] in
            var found: [Int: SearchHit] = [:]
            var missing = 0
            var lastShown = ContinuousClock.now
            await withTaskGroup(of: (Int, SearchHit?, Bool).self) { group in
                for (index, note) in notes.enumerated() {
                    let edited = unsaved[note.id]
                    group.addTask {
                        if Task.isCancelled { return (index, nil, false) }
                        let content: SearchableText = if let edited {
                            .text(edited)
                        } else {
                            await read(note.url)
                        }
                        let hit = Self.hit(query, note: note, content: content)
                        return (index, hit, content == .notDownloaded)
                    }
                }
                for await (index, hit, notDownloaded) in group {
                    guard !Task.isCancelled else { return }
                    found[index] = hit
                    if notDownloaded { missing += 1 }
                    // Show a long search's results as they come in.
                    if ContinuousClock.now - lastShown > .milliseconds(150) {
                        lastShown = .now
                        self?.show(found, notDownloaded: missing)
                    }
                }
            }
            guard !Task.isCancelled else { return }
            self?.show(found, notDownloaded: missing)
            self?.isSearching = false
        }
    }

    private func show(_ found: [Int: SearchHit], notDownloaded: Int) {
        results = found.sorted { $0.key < $1.key }.map(\.value)
        notDownloadedCount = notDownloaded
    }

    private nonisolated static func hit(
        _ query: String,
        note: Note,
        content: SearchableText
    ) -> SearchHit? {
        var excerpt: Excerpt?
        if case .text(let text) = content,
           let match = TextSearch.firstMatch(of: query, in: text) {
            excerpt = TextSearch.excerpt(of: text, around: match)
        }
        guard excerpt != nil || TextSearch.firstMatch(of: query, in: note.title) != nil else {
            return nil
        }
        return SearchHit(id: note.id, title: note.title, excerpt: excerpt)
    }
}
