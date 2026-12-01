import Foundation
import Testing
@testable import SnotesCore

struct TextSearchTests {
    private func excerpt(_ query: String, in text: String) throws -> Excerpt {
        let match = try #require(TextSearch.firstMatch(of: query, in: text))
        return TextSearch.excerpt(of: text, around: match)
    }

    @Test(arguments: ["cafe", "CAFÉ", "Café au"])
    func ignoresCaseAndDiacritics(query: String) {
        #expect(TextSearch.firstMatch(of: query, in: "un café au lait") != nil)
    }

    @Test func findsTheLastMatch() throws {
        let text = "cat Cat\ncat"
        let match = try #require(TextSearch.lastMatch(of: "CAT", in: text))

        #expect(text.distance(from: text.startIndex, to: match.lowerBound) == 8)
    }

    @Test func showsTheMatchingLine() throws {
        let result = try excerpt("dog", in: "first\n\tthe Dog barks \nlast")

        #expect(result == Excerpt(before: "the ", match: "Dog", after: " barks "))
    }

    @Test func shortensLongLines() throws {
        let long = String(repeating: "a", count: 500)
        let result = try excerpt("X", in: long + "X" + long)

        #expect(result.before == "…" + String(repeating: "a", count: 24))
        #expect(result.after.count == 80)
    }

    @Test(arguments: [
        ("end", "the end"), ("end", "the end\r\nmore"), ("\n", "a\nb"), ("a", "a"),
        ("b\nc", "ab\ncd"), ("🙂", "x 🙂 y"),
    ])
    func handlesLineEdges(query: String, text: String) throws {
        let result = try excerpt(query, in: text)

        let line = result.before + result.match + result.after
        let hasNewline = line.contains { $0.isNewline }

        #expect(!hasNewline)
    }
}

@MainActor
struct NoteSearchTests {
    private let home: TemporaryDirectory
    private let folder: URL
    private let store: NoteStore

    init() throws {
        home = try TemporaryDirectory()
        folder = try home.directory("notes")
        let suite = home.url.appending(path: "defaults").path(percentEncoded: false)
        store = NoteStore(
            locator: FolderLocator(homeDirectory: home.url),
            defaults: try #require(UserDefaults(suiteName: suite))
        )
    }

    private func add(_ name: String, _ text: String) throws {
        try home.file("notes/\(name)", text)
    }

    private func results(_ search: NoteSearch, for query: String? = nil) async -> [String] {
        if let query { search.query = query } else { search.update() }
        await search.task?.value
        return search.results.map(\.title)
    }

    @Test func matchesTitlesAndTextInListOrder() async throws {
        try add("c.txt", "a Needle here")
        try add("needle list.txt", "nothing")
        try add("a.js", "// needle")
        try add("b.txt", "hay")
        store.choose(folder: folder)
        let search = NoteSearch(store: store)

        #expect(await results(search, for: "needle") == ["a.js", "c", "needle list"])
        #expect(search.results.map { $0.excerpt?.match } == ["needle", "Needle", nil])
        #expect(!search.isSearching)
    }

    @Test func aBlankQueryIsNoSearch() async throws {
        try add("a.txt", "text")
        store.choose(folder: folder)
        let search = NoteSearch(store: store)
        _ = await results(search, for: "a")

        #expect(await results(search, for: "  ").isEmpty)
        #expect(!search.isActive)
    }

    @Test func searchesUnsavedEdits() async throws {
        try add("a.txt", "before")
        store.choose(folder: folder)
        store.selection = "a.txt"
        store.selectedDocument?.textDidChange { "after" }
        let search = NoteSearch(store: store)

        #expect(await results(search, for: "after") == ["a"])
        #expect(await results(search, for: "before").isEmpty)
    }

    @Test func seesFilesThatChanged() async throws {
        try add("a.txt", "one")
        store.choose(folder: folder)
        let search = NoteSearch(store: store)
        #expect(await results(search, for: "three") == [])

        try add("a.txt", "one two three")
        #expect(await results(search) == ["a"])
    }

    @Test func followsChangesToTheList() async throws {
        try add("a.txt", "word")
        store.choose(folder: folder)
        let search = NoteSearch(store: store)
        _ = await results(search, for: "word")

        store.rename("a.txt", to: "renamed")

        #expect(await results(search) == ["renamed"])
    }

    @Test func matchesOnlyTheTitleOfNonTextFiles() async throws {
        try Data([0x61, 0x62, 0x63, 0]).write(to: folder.appending(path: "image.png"))
        store.choose(folder: folder)
        let search = NoteSearch(store: store)

        #expect(await results(search, for: "abc").isEmpty)
        #expect(await results(search, for: "image") == ["image.png"])
    }

    @Test func countsNotesThatAreNotDownloaded() async throws {
        try add("here.txt", "word")
        try add("word in the cloud.txt", "")
        try add("cloud.txt", "word")
        store.choose(folder: folder)
        let search = NoteSearch(store: store) { url in
            url.lastPathComponent.contains("cloud") ? .notDownloaded : .text("word")
        }

        #expect(await results(search, for: "word") == ["here", "word in the cloud"])
        #expect(search.notDownloadedCount == 2)
    }

    @Test func onlyTheLatestQueryCounts() async throws {
        try add("apple.txt", "")
        try add("banana.txt", "")
        store.choose(folder: folder)
        let search = NoteSearch(store: store)

        search.query = "apple"
        let first = search.task
        #expect(await results(search, for: "banana") == ["banana"])
        await first?.value
        #expect(search.results.map(\.title) == ["banana"])
    }
}
