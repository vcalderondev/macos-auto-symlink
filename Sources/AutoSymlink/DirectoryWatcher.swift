import Foundation

/// Watches several directories for content changes (e.g. a new .app in /Applications).
final class DirectoryWatcher {
    private var sources: [DispatchSourceFileSystemObject] = []

    init(paths: [String], onChange: @escaping () -> Void) {
        for path in paths {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .rename, .link, .delete], queue: .main
            )
            source.setEventHandler(handler: onChange)
            source.setCancelHandler { close(fd) }
            source.resume()
            sources.append(source)
        }
    }

    deinit { sources.forEach { $0.cancel() } }
}
