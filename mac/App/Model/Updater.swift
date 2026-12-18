import AppKit
import HarmonicCore
import Security

/// Updates the way Token Receipt does them (D29): no framework. The app reads `latest.json` from
/// the updates site, downloads the zip it names, and keeps it only if it's newer and signed by our
/// team. Silent, like Harmonic: it checks at launch and every 4 hours, and a checked update waits
/// until you quit, then takes the app's place. Running sessions are never cut off.
@Observable
final class Updater {
    enum State: Equatable {
        case idle, checking
        /// Downloaded and checked; installs on quit, or now with Restart to Update.
        case ready(version: String)
    }

    private(set) var state = State.idle
    /// Says what a check from the menu found (the app shows it as a notice).
    @ObservationIgnored var report: (String) -> Void = { _ in }
    @ObservationIgnored private var staged: URL?
    @ObservationIgnored private var isChecking = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var quitObserver: NSObjectProtocol?
    private let paths: AppPaths
    /// This run's own folder in Updates, so two running copies never touch each other's files.
    private let work: URL

    init(paths: AppPaths = AppPaths()) {
        self.paths = paths
        work = paths.updates.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    /// Debug builds have no updates site, so they never check.
    var isAvailable: Bool { AppInfo.updatesHost != nil && AppInfo.isInstalledApp }

    func start() {
        guard isAvailable, timer == nil else { return }
        removeLeftovers()
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.installStaged() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 4 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.check(fromMenu: false) }
        }
        Task { await check(fromMenu: false) }
    }

    func check(fromMenu: Bool) async {
        guard isAvailable, !isChecking, let host = AppInfo.updatesHost else { return }
        // A waiting update keeps being checked against the feed: an app left open across several
        // releases would otherwise install the first one it saw, not the latest.
        let waiting: String? = if case .ready(let version) = state { version } else { nil }
        let have = waiting ?? AppInfo.version
        isChecking = true
        defer { isChecking = false }
        // While one waits, Restart to Update stays offered for it until a newer one is in hand.
        if waiting == nil { state = .checking }
        do {
            let request = URLRequest(
                url: host.appending(path: "latest.json"), cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 15)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.noFeed }
            let feed = try UpdateFeed(json: data)
            guard UpdateFeed.isVersion(feed.version, newerThan: have) else {
                if waiting == nil { state = .idle }
                if fromMenu {
                    report(
                        waiting.map { String(localized: "Version \($0) is ready. It installs when you quit, or choose Restart to Update.") }
                            ?? String(localized: "\(AppInfo.name) \(AppInfo.version) is the latest version."))
                }
                return
            }
            let (zip, _) = try await URLSession.shared.download(from: feed.url)
            // Each download in its own folder, so a failed one never touches the update already waiting.
            let folder = work.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            let requirement = Self.requirement
            let app = try await Task.detached {
                try Self.unpack(zip: zip, into: folder, newerThan: have, requirement: requirement)
            }.value
            if let old = staged { try? FileManager.default.removeItem(at: old.deletingLastPathComponent()) }
            staged = app
            state = .ready(version: feed.version)
            if fromMenu {
                report(String(localized: "Version \(feed.version) is ready. It installs when you quit, or choose Restart to Update."))
            }
        } catch {
            if waiting == nil { state = .idle }
            let code = (error as NSError)
            Analytics.capture(.updateFailed(reason: "\(code.domain) \(code.code)"))
            if fromMenu { report(String(localized: "Couldn't check for updates. \(error.localizedDescription)")) }
        }
    }

    /// Quits and opens again on the new version. The swap happens on the way out, so the relaunch
    /// waits for this process to be gone rather than for a fixed time.
    func restartToUpdate() {
        guard case .ready = state else { return }
        let relaunch = Process()
        relaunch.executableURL = URL(filePath: "/bin/sh")
        relaunch.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
            Bundle.main.bundleURL.path, String(ProcessInfo.processInfo.processIdentifier),
        ]
        try? relaunch.run()
        NSApp.terminate(nil)
    }

    /// Swaps the checked update in as the app quits. Contents, not the bundle: replacing the bundle
    /// needs write access to /Applications, which standard accounts lack, but they own the bundle
    /// they dragged in. Only renames within one volume, which can't stop halfway, and the old
    /// Contents are deleted only once the new ones are in place. Any failure leaves the app as it
    /// was, and the next launch checks again.
    private func installStaged() {
        guard let staged, case .ready(let version) = state else { return }
        self.staged = nil
        let fm = FileManager.default
        let bundle = Bundle.main.bundleURL
        let current = bundle.appending(path: "Contents")
        let parked = work.appending(path: "previous-Contents")
        var keepWork = false
        defer { if !keepWork { try? fm.removeItem(at: work) } }

        // Another running copy may have installed it already.
        if let onDisk = NSDictionary(contentsOf: current.appending(path: "Info.plist"))?["CFBundleShortVersionString"]
            as? String, !UpdateFeed.isVersion(version, newerThan: onDisk)
        {
            return
        }
        // On another volume a move is a copy, which can stop halfway; skip rather than risk it.
        guard Self.sameVolume(staged, bundle) else { return }
        // Checked again: the folder is the user's, and time has passed since the download.
        guard Self.isTrusted(staged, requirement: Self.requirement) else { return }
        do {
            try fm.moveItem(at: current, to: parked)
        } catch {
            return
        }
        do {
            try fm.moveItem(at: staged.appending(path: "Contents"), to: current)
        } catch {
            // Put the old Contents back. If even that fails, keep the folder: it holds the only copy.
            if (try? fm.moveItem(at: parked, to: current)) == nil { keepWork = true }
        }
    }

    /// Folders left by runs that crashed or were force-quit, a day or more old.
    private func removeLeftovers() {
        let fm = FileManager.default
        let dayAgo = Date.now.addingTimeInterval(-24 * 60 * 60)
        let items = (try? fm.contentsOfDirectory(at: paths.updates, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for item in items {
            let created = (try? item.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            // Never one that still holds an app's only Contents.
            let holdsOnlyCopy = fm.fileExists(atPath: item.appending(path: "previous-Contents").path)
            if created < dayAgo, !holdsOnlyCopy { try? fm.removeItem(at: item) }
        }
    }

    nonisolated private static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let key: Set<URLResourceKey> = [.volumeIdentifierKey]
        guard let left = (try? a.resourceValues(forKeys: key))?.volumeIdentifier,
            let right = (try? b.resourceValues(forKeys: key))?.volumeIdentifier
        else { return false }
        return left.isEqual(right)
    }

    // MARK: Checking a download

    enum UpdateError: LocalizedError {
        case noFeed, badArchive, notNewer, untrusted

        var errorDescription: String? {
            switch self {
            case .noFeed: String(localized: "The update site didn't answer.")
            case .badArchive: String(localized: "The download didn't contain the app.")
            case .notNewer: String(localized: "The download isn't newer than this version.")
            case .untrusted: String(localized: "The download isn't signed by \(AppInfo.name)'s developer.")
            }
        }
    }

    /// Only a Developer ID build of this app from this team. Pinned to the team, not the
    /// certificate, so a renewed certificate doesn't strand installed copies.
    private static var requirement: String {
        """
        anchor apple generic and identifier "\(AppInfo.bundleID)" \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
        and certificate leaf[subject.OU] = "\(AppInfo.signingTeam)"
        """
    }

    /// Unzips into `folder` and returns the app if it's newer and ours; otherwise throws and keeps nothing.
    nonisolated private static func unpack(zip: URL, into folder: URL, newerThan running: String, requirement: String)
        throws -> URL
    {
        let fm = FileManager.default
        try? fm.removeItem(at: folder)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let ditto = Process()
            ditto.executableURL = URL(filePath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zip.path, folder.path]
            try ditto.run()
            ditto.waitUntilExit()
            try? fm.removeItem(at: zip)
            guard ditto.terminationStatus == 0,
                let app = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                    .first(where: { $0.pathExtension == "app" }),
                let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")),
                let version = info["CFBundleShortVersionString"] as? String
            else { throw UpdateError.badArchive }
            guard UpdateFeed.isVersion(version, newerThan: running) else { throw UpdateError.notNewer }
            guard isTrusted(app, requirement: requirement) else { throw UpdateError.untrusted }
            return app
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    /// The zip has no signature of its own, so the app's code signature is what proves it's ours.
    nonisolated private static func isTrusted(_ app: URL, requirement text: String) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
            SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}
