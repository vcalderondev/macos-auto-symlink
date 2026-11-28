import AppKit

/// Helpers for folders that macOS privacy protection blocks.
enum Privacy {
    /// System Settings → Privacy & Security → Full Disk Access.
    static let fullDiskAccessURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    static func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(fullDiskAccessURL)
    }

    /// Full Disk Access only applies to processes started after it was granted, so the app has to
    /// restart itself. A detached shell waits for this instance to exit, then opens the bundle again.
    static func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                          Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier)]
        try? task.run()
        NSApp.terminate(nil)
    }
}
