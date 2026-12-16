import Foundation
import Testing

@testable import HarmonicCore

@Suite("library.json")
struct LibraryFileTests {
    private func sample() -> LibraryFile {
        var project = Samples.mealPlanner
        project.addedAt = Date(timeIntervalSince1970: 1_796_000_000)
        project.ideas = project.ideas.map { idea in
            var idea = idea
            idea.createdAt = Date(timeIntervalSince1970: 1_796_000_000)
            return idea
        }
        return LibraryFile(projects: [project])
    }

    @Test("Round-trips without losing anything")
    func roundTrip() throws {
        let file = sample()
        #expect(try LibraryFile.decode(file.encoded()) == file)
    }

    @Test("Round-trips closed sessions too")
    func roundTripClosed() throws {
        var file = sample()
        let idea = try #require(file.projects.first?.ideas.first)
        file.closed = [
            ClosedIdea(
                idea: idea, projectID: file.projects[0].id, trashedPath: "/Users/x/.Trash/copy",
                closedAt: Date(timeIntervalSince1970: 1_796_000_000))
        ]
        #expect(try LibraryFile.decode(file.encoded()) == file)
    }

    @Test("A library from before closed sessions were kept reads as having none")
    func olderFile() throws {
        let json = #"{"schemaVersion": 1, "projects": []}"#
        #expect(try LibraryFile.decode(Data(json.utf8)).closed.isEmpty)
    }

    @Test("Is written with the current schema version")
    func schemaVersion() throws {
        let json = try #require(String(data: sample().encoded(), encoding: .utf8))
        #expect(json.contains("\"schemaVersion\" : \(LibraryFile.currentSchemaVersion)"))
    }

    @Test("Refuses a library from a newer Harmonic instead of losing data")
    func newerSchema() throws {
        var file = sample()
        file.schemaVersion = LibraryFile.currentSchemaVersion + 1
        let data = try file.encoded()
        #expect(throws: LibraryFile.ReadError.newerSchema(found: 2, supported: 1)) {
            try LibraryFile.decode(data)
        }
    }
}

@Suite("Text helpers")
struct TextTests {
    @Test(
        "Slugs are short, lowercase and safe for folders and branches",
        arguments: [
            ("Make the hero punchier!", "make-the-hero-punchier"),
            ("Café menu: dark theme", "cafe-menu-dark-theme"),
            ("Add a pricing table with three plans", "add-a-pricing-table-with"),
            ("???", "idea"),
        ])
    func slugs(input: String, expected: String) {
        #expect(input.slugified == expected)
    }

    @Test("Shell quoting survives single quotes")
    func shellQuoting() {
        #expect("it's".shellQuoted == "'it'\\''s'")
    }
}

@Suite("Shell")
struct ShellTests {
    @Test("Returns trimmed output")
    func output() async throws {
        #expect(try await Shell.run("/bin/echo", ["  hello  "]) == "hello")
    }

    @Test("Throws with the output when a command fails")
    func failure() async {
        await #expect(throws: Shell.Failure.self) {
            try await Shell.run("/bin/sh", ["-c", "echo nope; exit 3"])
        }
    }

    @Test("Stops a command that runs past its timeout")
    func timeout() async {
        let start = ContinuousClock.now
        _ = try? await Shell.run("/bin/sleep", ["5"], timeout: .milliseconds(200))
        #expect(ContinuousClock.now - start < .seconds(2))
    }
}
