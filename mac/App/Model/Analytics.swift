import Foundation
import HarmonicCore

/// Anonymous usage counts, posted straight to PostHog's capture API with no SDK, the way Token
/// Receipt does it (D29). On by default, with a line in onboarding and a switch in Settings.
///
/// Each event carries a random id for this copy of the app, the app and macOS versions and the
/// chip. Only the events below exist, and none carries a prompt, a path, a file or a project's
/// name. No person profiles. Nothing is queued: an event is sent when it happens or not at all, so
/// the switch stops everything at once. Debug builds have no key and send nothing.
enum Analytics {
    enum Event {
        case firstOpen
        case updated(from: String)
        /// Once a day, so copies left open for days still count as in use.
        case active(agents: [AgentKind])
        case sessionStarted(agent: AgentKind, inProject: Bool, withTask: Bool)
        case sessionKept(repo: Bool)
        case compareOpened(sessions: Int)
        case updateFailed(reason: String)

        var name: String {
            switch self {
            case .firstOpen: "app_first_open"
            case .updated: "app_updated"
            case .active: "app_active"
            case .sessionStarted: "session_started"
            case .sessionKept: "session_kept"
            case .compareOpened: "compare_opened"
            case .updateFailed: "update_failed"
            }
        }

        var properties: [String: Any] {
            switch self {
            case .firstOpen: [:]
            case .updated(let from): ["from_version": from]
            case .active(let agents):
                Dictionary(uniqueKeysWithValues: AgentKind.allCases.map { ("\($0.rawValue)_installed", agents.contains($0)) })
            case .sessionStarted(let agent, let inProject, let withTask):
                ["agent": agent.rawValue, "in_project": inProject, "with_task": withTask]
            case .sessionKept(let repo): ["kind": repo ? "repo" : "folder"]
            case .compareOpened(let sessions): ["sessions": sessions]
            case .updateFailed(let reason): ["error": reason]
            }
        }
    }

    /// A key in this build (Release only); decides whether onboarding and Settings mention analytics.
    static var isAvailable: Bool { !AppInfo.analyticsKey.isEmpty && AppInfo.isInstalledApp }
    private static var isSharing: Bool { isAvailable && UserDefaults.standard.bool(forKey: SettingsKey.shareUsage) }

    private static let installIDKey = "analyticsInstallID"
    private static let lastVersionKey = "analyticsLastVersion"
    private static let lastActiveDayKey = "analyticsLastActiveDay"

    /// At launch: a first open, or an update since the last run.
    static func appLaunched() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: installIDKey) == nil {
            capture(.firstOpen)
        } else if let previous = defaults.string(forKey: lastVersionKey), previous != AppInfo.version {
            capture(.updated(from: previous))
        }
        defaults.set(AppInfo.version, forKey: lastVersionKey)
    }

    /// After agents are detected; sends `app_active` at most once a calendar day.
    static func activeToday(agents: [AgentKind]) {
        let today = Date.now.formatted(.iso8601.year().month().day())
        guard isSharing, UserDefaults.standard.string(forKey: lastActiveDayKey) != today else { return }
        UserDefaults.standard.set(today, forKey: lastActiveDayKey)
        capture(.active(agents: agents))
    }

    static func capture(_ event: Event) {
        guard isSharing, let endpoint = URL(string: AppInfo.analyticsHost)?.appending(path: "i/v0/e/") else { return }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var properties = event.properties
        properties["$app_version"] = AppInfo.version
        properties["$app_build"] = AppInfo.build
        properties["$os"] = "macOS"
        properties["$os_version"] = "\(os.majorVersion).\(os.minorVersion)"
        properties["arch"] = architecture
        properties["$lib"] = AppInfo.bundleID
        // Anonymous events: PostHog makes no person profile.
        properties["$process_person_profile"] = false
        let body: [String: Any] = [
            "api_key": AppInfo.analyticsKey,
            "event": event.name,
            "distinct_id": installID,
            "timestamp": Date.now.formatted(.iso8601),
            "properties": properties,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        URLSession.shared.dataTask(with: request).resume()
    }

    /// A random id for this copy of the app, not tied to the Mac or the person.
    private static var installID: String {
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: installIDKey) { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: installIDKey)
        return id
    }

    private static var architecture: String {
        #if arch(arm64)
            "arm64"
        #else
            "x86_64"
        #endif
    }
}
