import Foundation
#if os(macOS)
import CoreServices
#endif

/// Reports changes in the notes folder, from this or any other program.
///
/// A file presenter hears about coordinated changes, which is how iCloud works,
/// including new conflict versions. On the Mac an event stream also catches
/// programs that write files without coordinating.
final class FolderWatcher: NSObject, NSFilePresenter, @unchecked Sendable {
    /// Called on a background queue with a path that changed.
    typealias Handler = @Sendable (URL) -> Void

    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    private let folder: URL
    private let changed: Handler
    #if os(macOS)
    private var stream: FSEventStreamRef?
    #endif

    init(folder: URL, changed: @escaping Handler) {
        self.folder = folder
        self.changed = changed
        presentedItemURL = folder
        presentedItemOperationQueue = OperationQueue()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
        super.init()
        NSFileCoordinator.addFilePresenter(self)
        startEventStream()
    }

    /// Must be called to release the watcher.
    func stop() {
        NSFileCoordinator.removeFilePresenter(self)
        #if os(macOS)
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        #endif
    }

    func presentedItemDidChange() { changed(folder) }
    func presentedItemDidMove(to newURL: URL) { changed(folder) }
    func presentedSubitemDidAppear(at url: URL) { changed(url) }
    func presentedSubitemDidChange(at url: URL) { changed(url) }

    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        changed(newURL)
    }

    func presentedSubitem(at url: URL, didGain version: NSFileVersion) {
        changed(url)
    }

    func presentedSubitem(at url: URL, didResolve version: NSFileVersion) {
        changed(url)
    }

    func accommodatePresentedSubitemDeletion(
        at url: URL,
        completionHandler: @escaping @Sendable ((any Error)?) -> Void
    ) {
        completionHandler(nil)
        changed(url)
    }

    private func startEventStream() {
        #if os(macOS)
        // The stream owns the handler, so a late event cannot outlive it.
        final class Box {
            let changed: Handler
            init(_ changed: @escaping Handler) { self.changed = changed }
        }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passRetained(Box(changed)).toOpaque(),
            retain: nil,
            release: { info in
                if let info { Unmanaged<Box>.fromOpaque(info).release() }
            },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
            let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            for path in paths.prefix(count) {
                box.changed(URL(filePath: path))
            }
        }
        let flags = kFSEventStreamCreateFlagFileEvents
            | kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagWatchRoot
        guard let stream = FSEventStreamCreate(
            nil,
            callback,
            &context,
            [folder.path(percentEncoded: false)] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.2,
            FSEventStreamCreateFlags(flags)
        ) else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "Snotes.FolderWatcher"))
        FSEventStreamStart(stream)
        self.stream = stream
        #endif
    }
}
