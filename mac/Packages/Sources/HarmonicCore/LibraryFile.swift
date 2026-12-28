import Foundation

/// The saved shape of `library.json` in Application Support (D14): human-readable, versioned,
/// written atomically.
public struct LibraryFile: Codable, Equatable, Sendable {
    /// Bump this when the shape changes, and teach `decode` to read the old one.
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var projects: [Project]
    /// Sessions closed recently, newest first, so they can be reopened (D39). Files written before
    /// D39 don't have it; they read as none, and older versions ignore it.
    public var closed: [ClosedIdea]
    /// What the user wants done, in their own words, and the jobs made from it (D62).
    public var directions: String
    public var jobs: [Job]

    public init(projects: [Project] = [], closed: [ClosedIdea] = [], directions: String = "", jobs: [Job] = []) {
        self.schemaVersion = Self.currentSchemaVersion
        self.projects = projects
        self.closed = closed
        self.directions = directions
        self.jobs = jobs
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, projects, closed, directions, jobs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        projects = try container.decode([Project].self, forKey: .projects)
        closed = try container.decodeIfPresent([ClosedIdea].self, forKey: .closed) ?? []
        directions = try container.decodeIfPresent(String.self, forKey: .directions) ?? ""
        jobs = try container.decodeIfPresent([Job].self, forKey: .jobs) ?? []
    }

    public enum ReadError: Error, Equatable {
        /// Written by a newer Harmonic. Refuse rather than lose data.
        case newerSchema(found: Int, supported: Int)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> LibraryFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(LibraryFile.self, from: data)
        guard file.schemaVersion <= currentSchemaVersion else {
            throw ReadError.newerSchema(found: file.schemaVersion, supported: currentSchemaVersion)
        }
        return file
    }

    /// Writes atomically, so a crash mid-write never leaves a broken library.
    public func write(to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoded().write(to: url, options: .atomic)
    }
}
