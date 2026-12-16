import Foundation

/// The app's name and keys, read from Info.plist, which gets them from Config/Brand.xcconfig (D29).
/// Swift code asks here instead of spelling the name out, so a rename touches one file.
/// Reading Info.plist is safe from any thread, so this isn't tied to the main actor.
nonisolated enum AppInfo {
    static var name: String { string("CFBundleDisplayName") ?? string("CFBundleName") ?? "ZombieCrew" }
    static var version: String { string("CFBundleShortVersionString") ?? "0" }

    static var build: String { string("CFBundleVersion") ?? "0" }
    static var bundleID: String { Bundle.main.bundleIdentifier ?? "" }
    static var signingTeam: String { string("SigningTeam") ?? "" }

    static var analyticsKey: String { string("AnalyticsKey") ?? "" }
    static var analyticsHost: String { string("AnalyticsHost") ?? "" }
    /// The Netlify site with latest.json; nil in Debug builds, which never update.
    static var updatesHost: URL? { string("UpdatesHost").flatMap(URL.init(string:)) }
    /// Running as an installed app, not from Xcode's build folder or a test.
    static var isInstalledApp: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// A value, or nil when the key is missing or was left empty in Brand.xcconfig.
    private static func string(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }
}
