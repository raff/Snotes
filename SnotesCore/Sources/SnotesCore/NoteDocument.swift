import Foundation
import Observation

/// A note that has been opened: its text, and the job of saving it safely.
///
/// A save never overwrites changes made elsewhere. If the file no longer holds
/// what was last read or written, the local text goes to a conflict copy and
/// the document takes the version on disk.
@MainActor
@Observable
public final class NoteDocument {
    public enum Content: Equatable {
        case text
        /// Waiting for the file to arrive from iCloud.
        case downloading
        /// The file cannot be edited, and is never written.
        case unavailable(String)
    }

    /// A conflict copy the user should be told about.
    public struct ConflictNotice: Equatable, Sendable {
        public enum Origin: Sendable {
            /// The copy holds the text typed here.
            case thisMac
            /// The copy holds a version iCloud could not reconcile.
            case iCloud
        }

        public let copyName: String
        public let origin: Origin
    }

    /// Larger files are not opened in the editor.
    nonisolated static let sizeLimit = 10_000_000

    public private(set) var url: URL
    public private(set) var content = Content.text
    /// Increases when the text is replaced from disk, so editors can reload.
    public private(set) var revision = 0
    public private(set) var saveError: String?
    /// For a rich note, fonts it names that are not installed here. Saving an
    /// edit would replace them with similar ones, whatever Mac the note is next
    /// opened on.
    public private(set) var missingFonts: [String] = []
    /// The user chose to edit despite the missing fonts.
    public var acceptsFontLoss = false
    /// True while the editor should refuse changes that would lose fonts.
    public var isLockedForMissingFonts: Bool { !missingFonts.isEmpty && !acceptsFontLoss }
    /// Set when a conflict copy was made, until the user dismisses the notice.
    public var conflict: ConflictNotice?

    /// True once the store has dropped this document.
    @ObservationIgnored public private(set) var isDiscarded = false

    /// Supplies the edited text. Non-nil means there are unsaved changes.
    @ObservationIgnored private var pendingText: (() -> String)?
    /// For a rich note, supplies the file's contents. Set with `pendingText`.
    @ObservationIgnored private var pendingRich: (() -> Data)?
    @ObservationIgnored private var cleanText = ""
    @ObservationIgnored private var diskData: Data?
    /// The file as it was when last read or written.
    @ObservationIgnored private var status: FileStatus?
    @ObservationIgnored private var format = TextFileFormat()
    @ObservationIgnored private var schedule: SaveSchedule
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private(set) var download: Task<Void, Never>?
    @ObservationIgnored private let fileSystem: FileSystem
    @ObservationIgnored private let now: () -> Date
    /// Called when saving creates a file that may not be listed yet.
    @ObservationIgnored private let didCreateFile: () -> Void
    /// Called with the old URL after following a rename made elsewhere.
    @ObservationIgnored private let didFollowRename: (NoteDocument, URL) -> Void

    init(
        url: URL,
        schedule: SaveSchedule = SaveSchedule(),
        fileSystem: FileSystem = .live,
        now: @escaping () -> Date = Date.init,
        didCreateFile: @escaping () -> Void = {},
        didFollowRename: @escaping (NoteDocument, URL) -> Void = { _, _ in }
    ) {
        self.url = url
        self.schedule = schedule
        self.fileSystem = fileSystem
        self.now = now
        self.didCreateFile = didCreateFile
        self.didFollowRename = didFollowRename
        reloadIfClean()
    }

    public var isDirty: Bool { pendingText != nil }

    public var text: String { pendingText?() ?? cleanText }

    /// True for a note kept as RTF.
    public var isRich: Bool { NoteFormat(fileExtension: url.pathExtension) == .richText }

    /// The RTF file as last read or written, for the editor to show. Nil until
    /// there is a file; empty for a new note.
    public var richData: Data? { diskData }

    /// Call after every edit. `text` and `rich` are read only when it is time
    /// to save; a rich note must supply `rich`, the RTF to write.
    public func textDidChange(_ text: @escaping () -> String, rich: (() -> Data)? = nil) {
        guard content == .text, !isDiscarded else { return }
        pendingText = text
        pendingRich = rich
        saveLater(at: schedule.deadline(afterEditAt: .now))
    }

    /// Saves unsaved changes now. Returns false if they are still unsaved.
    ///
    /// Never waits for a download, so it is safe to call while quitting.
    @discardableResult
    public func save() -> Bool {
        guard let pendingText else { return true }
        timer?.cancel()
        followRename()
        let text = pendingText()
        let data = pendingRich?() ?? format.encode(text)
        do {
            if let current = fileSystem.status(url), !current.isDownloaded {
                try saveWhileEvicted(text, data, over: current)
                return true
            }
            var wasMissing = false
            let otherVersion: Data? = try NoteFile.update(url) { target in
                let current = try NoteFile.contentsIfPresent(target)
                wasMissing = current == nil
                if let current, current != diskData, current != data {
                    return current
                }
                if current != data {
                    try NoteFile.writeKeepingCreationDate(data, to: target)
                }
                return nil
            }
            if let otherVersion {
                try keepAsConflictCopy(data)
                clearPending()
                status = fileSystem.status(url)
                apply(otherVersion)
            } else {
                diskData = data
                status = fileSystem.status(url)
                cleanText = text
                clearPending()
            }
            saveSucceeded()
            if wasMissing || otherVersion != nil { didCreateFile() }
            return true
        } catch {
            saveError = error.localizedDescription
            saveLater(at: .now + schedule.maximum)
            return false
        }
    }

    /// Saves when the file's contents are in iCloud only, so cannot be
    /// compared with what was last read.
    private func saveWhileEvicted(_ text: String, _ data: Data, over current: FileStatus) throws {
        if status.map(current.hasSameContents) ?? false {
            // Only evicted since it was read.
            try NoteFile.replace(url, with: data)
            diskData = data
            status = fileSystem.status(url)
            cleanText = text
            clearPending()
            saveSucceeded()
        } else {
            // A newer version is waiting in iCloud, so leave it alone.
            try keepAsConflictCopy(data)
            clearPending()
            saveSucceeded()
            reloadIfClean()
            didCreateFile()
        }
    }

    /// Brings the document up to date after changes in the folder.
    func syncWithDisk() {
        followRename()
        if isDirty {
            // Save at once if the file changed, so that a conflict shows now.
            // Otherwise the edits wait for their usual time.
            let current = fileSystem.status(url)
            if current == nil || current != status { save() }
        } else {
            reloadIfClean()
        }
    }

    /// If the file was renamed in its folder, continues with the new name.
    ///
    /// - Parameter names: the folder's filenames, if already listed.
    func followRename(among names: [String]? = nil) {
        guard let status else { return }
        let folder = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        // Compare names exactly: a change of case alone is also a rename.
        guard let names = names ?? (try? FileManager.default.contentsOfDirectory(
                  atPath: folder.path(percentEncoded: false))),
              !names.contains(name)
        else { return }
        for candidate in names where !candidate.hasPrefix(".") {
            let destination = folder.appending(path: candidate)
            if let found = fileSystem.status(destination), found.isSameFile(as: status) {
                let old = url
                didMove(to: destination)
                didFollowRename(self, old)
                return
            }
        }
    }

    /// Picks up changes made elsewhere. Does nothing if there are unsaved edits.
    /// A file that is only in iCloud is fetched in the background.
    public func reloadIfClean() {
        guard pendingText == nil, !isDiscarded else { return }
        guard let current = fileSystem.status(url) else {
            makeUnavailable("The file is missing.")
            return
        }
        guard current.size <= Self.sizeLimit else {
            makeUnavailable("The file is too large to edit.")
            return
        }
        guard current.isDownloaded else {
            // Eviction alone does not change a file already read.
            if diskData == nil || !(status.map(current.hasSameContents) ?? false) {
                startDownload()
            }
            return
        }
        cancelDownload()
        do {
            let data = try NoteFile.read(url)
            status = fileSystem.status(url)
            if data != diskData { apply(data) }
        } catch {
            makeUnavailable(error.localizedDescription)
        }
    }

    /// Follows a rename of the file.
    func didMove(to url: URL) {
        self.url = url
        if download != nil {
            cancelDownload()
            startDownload()
        }
    }

    func discard() {
        timer?.cancel()
        cancelDownload()
        isDiscarded = true
    }

    private func startDownload() {
        // Remember which file this is, so that a rename can still be followed.
        status = fileSystem.status(url)
        guard download == nil else { return }
        diskData = nil
        cleanText = ""
        setContent(.downloading)
        let url = url
        download = Task { [weak self, fileSystem] in
            let result: Result<Data, any Error>
            do {
                result = .success(try await fileSystem.download(url))
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            self.download = nil
            switch result {
            case .success(let data):
                self.status = fileSystem.status(url)
                self.apply(data)
            case .failure(let error):
                self.makeUnavailable("Could not download it. \(error.localizedDescription)")
            }
        }
    }

    private func cancelDownload() {
        download?.cancel()
        download = nil
    }

    private func clearPending() {
        pendingText = nil
        pendingRich = nil
    }

    private func saveSucceeded() {
        saveError = nil
        schedule.reset()
    }

    private func keepAsConflictCopy(_ data: Data) throws {
        let copy = try ConflictCopy.write(data, of: url, date: now())
        conflict = ConflictNotice(copyName: copy.lastPathComponent, origin: .thisMac)
    }

    private func apply(_ data: Data) {
        diskData = data
        missingFonts = isRich ? RichText.missingFonts(in: data) : []
        if missingFonts.isEmpty { acceptsFontLoss = false }
        if isRich {
            if let text = RichText.plainText(from: data) {
                cleanText = text
                content = .text
            } else {
                cleanText = ""
                content = .unavailable("It is not a readable RTF file.")
            }
        } else if let decoded = TextFileFormat.decode(data) {
            format = decoded.format
            cleanText = decoded.text
            content = .text
        } else {
            cleanText = ""
            content = .unavailable("It is not a UTF-8 text file.")
        }
        revision += 1
    }

    private func makeUnavailable(_ reason: String) {
        cancelDownload()
        diskData = nil
        cleanText = ""
        setContent(.unavailable(reason))
    }

    private func setContent(_ new: Content) {
        if content != new {
            content = new
            revision += 1
        }
    }

    private func saveLater(at deadline: ContinuousClock.Instant) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            if !Task.isCancelled { self?.save() }
        }
    }
}
