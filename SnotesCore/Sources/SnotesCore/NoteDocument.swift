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
        /// The file cannot be edited, and is never written.
        case unavailable(String)
    }

    /// Larger files are not opened in the editor.
    nonisolated static let sizeLimit = 10_000_000

    public private(set) var url: URL
    public private(set) var content = Content.text
    /// Increases when the text is replaced from disk, so editors can reload.
    public private(set) var revision = 0
    public private(set) var saveError: String?
    /// Set when a conflict copy was made, until the user dismisses the notice.
    public var conflictCopyName: String?

    /// True once the store has dropped this document.
    @ObservationIgnored public private(set) var isDiscarded = false

    /// Supplies the edited text. Non-nil means there are unsaved changes.
    @ObservationIgnored private var pendingText: (() -> String)?
    @ObservationIgnored private var cleanText = ""
    @ObservationIgnored private var diskData: Data?
    @ObservationIgnored private var format = TextFileFormat()
    @ObservationIgnored private var schedule: SaveSchedule
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let now: () -> Date
    /// Called when saving creates a file that may not be listed yet.
    @ObservationIgnored private let didCreateFile: () -> Void

    init(
        url: URL,
        schedule: SaveSchedule = SaveSchedule(),
        now: @escaping () -> Date = Date.init,
        didCreateFile: @escaping () -> Void = {}
    ) {
        self.url = url
        self.schedule = schedule
        self.now = now
        self.didCreateFile = didCreateFile
        reloadIfClean()
    }

    public var isDirty: Bool { pendingText != nil }

    public var text: String { pendingText?() ?? cleanText }

    /// Call after every edit. `text` is read only when it is time to save.
    public func textDidChange(_ text: @escaping () -> String) {
        guard content == .text, !isDiscarded else { return }
        pendingText = text
        saveLater(at: schedule.deadline(afterEditAt: .now))
    }

    /// Saves unsaved changes now. Returns false if they are still unsaved.
    @discardableResult
    public func save() -> Bool {
        guard let pendingText else { return true }
        timer?.cancel()
        let text = pendingText()
        let data = format.encode(text)
        do {
            var wasMissing = false
            let otherVersion: Data? = try NoteFile.update(url) { target in
                let current = try NoteFile.contentsIfPresent(target)
                wasMissing = current == nil
                if let current, current != diskData, current != data {
                    return current
                }
                if current != data {
                    try data.write(to: target, options: .atomic)
                }
                return nil
            }
            if let otherVersion {
                conflictCopyName = try writeConflictCopy(data).lastPathComponent
                self.pendingText = nil
                apply(otherVersion)
            } else {
                diskData = data
                cleanText = text
                self.pendingText = nil
            }
            saveError = nil
            schedule.reset()
            if wasMissing || otherVersion != nil { didCreateFile() }
            return true
        } catch {
            saveError = error.localizedDescription
            saveLater(at: .now + schedule.maximum)
            return false
        }
    }

    /// Picks up changes made elsewhere. Does nothing if there are unsaved edits.
    public func reloadIfClean() {
        guard pendingText == nil else { return }
        do {
            let size = try url.resourceValuesWithoutCache(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= Self.sizeLimit else {
                makeUnavailable("The file is too large to edit.")
                return
            }
            let data = try NoteFile.read(url)
            if data != diskData { apply(data) }
        } catch {
            makeUnavailable(error.localizedDescription)
        }
    }

    /// Follows a rename of the file.
    func didMove(to url: URL) {
        self.url = url
    }

    func discard() {
        timer?.cancel()
        isDiscarded = true
    }

    private func apply(_ data: Data) {
        diskData = data
        if let decoded = TextFileFormat.decode(data) {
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
        diskData = nil
        cleanText = ""
        if content != .unavailable(reason) {
            content = .unavailable(reason)
            revision += 1
        }
    }

    private func writeConflictCopy(_ data: Data) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmm"
        let name = url.lastPathComponent as NSString
        let base = "\(name.deletingPathExtension) (conflict \(formatter.string(from: now())))"
        let suffix = name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"
        var number = 1
        while true {
            let candidate = url.deletingLastPathComponent()
                .appending(path: (number == 1 ? base : "\(base) \(number)") + suffix)
            do {
                try NoteFile.create(candidate, containing: data)
                return candidate
            } catch CocoaError.fileWriteFileExists where number < 100 {
                number += 1
            }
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

private extension URL {
    func resourceValuesWithoutCache(forKeys keys: Set<URLResourceKey>) throws -> URLResourceValues {
        var url = self
        url.removeAllCachedResourceValues()
        return try url.resourceValues(forKeys: keys)
    }
}
