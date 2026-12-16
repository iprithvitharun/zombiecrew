import Foundation

/// The updates site's `latest.json`, `{"version": "0.2.0", "url": "https://…/App.zip"}`, and the
/// order of versions (D29). The same shape Token Receipt uses.
public struct UpdateFeed: Decodable, Equatable, Sendable {
    public let version: String
    public let url: URL

    public init(version: String, url: URL) {
        self.version = version
        self.url = url
    }

    public init(json: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: json)
    }

    /// Part by part, as numbers: "0.10.0" is newer than "0.9.1"; missing parts count as 0.
    public static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let left = a.split(separator: ".").map { Int($0) ?? 0 }
        let right = b.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let x = index < left.count ? left[index] : 0
            let y = index < right.count ? right[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}
