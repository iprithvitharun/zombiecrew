import AppKit
import HarmonicCore

/// Opens the app again when it closes without being asked to: it crashed, or macOS stopped it to free memory
/// (D61). Sessions, wake-ups and the phone all depend on it being open.
///
/// While the app runs, a file holds its process ID. Quitting removes the file. A small script outside the app
/// waits for the process to end, and opens the app again if the file is still there.
@MainActor
enum Reopener {
    /// It opened again by itself this time, so the user can be told.
    private(set) static var cameBack = false

    /// Quitting within this long of starting means something is wrong with starting, and trying again would
    /// go round for ever.
    private static let settled = 60

    private static var marker: URL { AppPaths().root.appending(path: "running") }

    static func start() {
        let marker = marker
        // The last run left its file, and nobody else has: `quitIfAlreadyOpen` has seen to that.
        cameBack = FileManager.default.fileExists(atPath: marker.path) && isOn
        try? FileManager.default.removeItem(at: marker)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            try? FileManager.default.removeItem(at: marker)
        }
        if isOn { watch() }
    }

    /// The setting changed.
    static func update() {
        if isOn { watch() } else { try? FileManager.default.removeItem(at: marker) }
    }

    private static var isOn: Bool { UserDefaults.standard.bool(forKey: SettingsKey.reopensItself) }

    private static func watch() {
        let pid = ProcessInfo.processInfo.processIdentifier
        try? FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? String(contentsOf: marker, encoding: .utf8)) != "\(pid)\n",
            (try? Data("\(pid)\n".utf8).write(to: marker)) != nil
        else { return }
        let watcher = Process()
        watcher.executableURL = URL(filePath: "/bin/bash")
        watcher.arguments = ["-c", script, "crew-reopener", "\(pid)", marker.path, Bundle.main.bundlePath, "\(settled)"]
        watcher.standardInput = FileHandle.nullDevice
        watcher.standardOutput = FileHandle.nullDevice
        watcher.standardError = FileHandle.nullDevice
        try? watcher.run()
    }

    /// Ends quietly once the file is gone or belongs to another run.
    private static let script = """
        mine() { [ "$(cat "$2" 2>/dev/null)" = "$1" ]; }
        while kill -0 "$1" 2>/dev/null; do mine "$1" "$2" || exit 0; sleep 5; done
        mine "$1" "$2" || exit 0
        [ $(( $(date +%s) - $(stat -f %m "$2") )) -ge "$4" ] || { rm -f "$2"; exit 0; }
        sleep 1
        [ -d "$3" ] && exec open -g "$3"
        """
}
