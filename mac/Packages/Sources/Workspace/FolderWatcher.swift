import CoreServices
import Foundation

/// Watches a folder with FSEvents and reports files that were created or changed.
public enum FolderWatcher {
    /// Changed file URLs under `folder`, batched about every 0.3 s. Stops when the consuming task ends.
    public static func changes(in folder: URL) -> AsyncStream<[URL]> {
        AsyncStream { continuation in
            let sink = Sink(continuation)
            var context = FSEventStreamContext(
                version: 0, info: Unmanaged.passRetained(sink).toOpaque(), retain: nil,
                release: { info in info.map { Unmanaged<Sink>.fromOpaque($0).release() } }, copyDescription: nil)

            let flags = UInt32(
                kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                    | kFSEventStreamCreateFlagNoDefer)
            guard
                let stream = FSEventStreamCreate(
                    nil, Self.callback, &context, [folder.path] as CFArray,
                    FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags)
            else {
                continuation.finish()
                return
            }
            // FSEvents needs a queue to deliver on; this is its only use in the app.
            FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "build.harmonic.next.folder-watcher"))
            FSEventStreamStart(stream)

            let handle = StreamHandle(stream)
            continuation.onTermination = { _ in handle.stop() }
        }
    }

    private static let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
        guard let info, let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }
        let sink = Unmanaged<Sink>.fromOpaque(info).takeUnretainedValue()
        let changed = (0..<count).compactMap { index -> URL? in
            let flag = Int(flags[index])
            guard flag & kFSEventStreamEventFlagItemIsFile != 0, flag & kFSEventStreamEventFlagItemRemoved == 0 else {
                return nil
            }
            return URL(filePath: paths[index])
        }
        if !changed.isEmpty { sink.continuation.yield(changed) }
    }

    private final class Sink: Sendable {
        let continuation: AsyncStream<[URL]>.Continuation
        init(_ continuation: AsyncStream<[URL]>.Continuation) { self.continuation = continuation }
    }

    /// FSEventStreamRef isn't Sendable; this owns it and is only touched once, to stop it.
    private final class StreamHandle: @unchecked Sendable {
        private let stream: FSEventStreamRef
        init(_ stream: FSEventStreamRef) { self.stream = stream }
        func stop() {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
