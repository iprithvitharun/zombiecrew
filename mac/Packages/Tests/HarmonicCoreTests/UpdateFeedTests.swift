import Foundation
import HarmonicCore
import Testing

struct UpdateFeedTests {
    @Test("Versions compare as numbers, part by part")
    func order() {
        #expect(UpdateFeed.isVersion("0.10.0", newerThan: "0.9.1"))
        #expect(UpdateFeed.isVersion("1.0", newerThan: "0.99.99"))
        #expect(UpdateFeed.isVersion("0.2.1", newerThan: "0.2"))
        #expect(!UpdateFeed.isVersion("0.2.0", newerThan: "0.2"))
        #expect(!UpdateFeed.isVersion("0.1.9", newerThan: "0.2.0"))
        #expect(!UpdateFeed.isVersion("0.2.0", newerThan: "0.2.0"))
    }

    @Test("Reads latest.json; anything else is an error")
    func decode() throws {
        let feed = try UpdateFeed(json: Data(#"{"version":"0.2.0","url":"https://example.com/App.zip"}"#.utf8))
        #expect(feed == UpdateFeed(version: "0.2.0", url: URL(string: "https://example.com/App.zip")!))
        #expect(throws: (any Error).self) { try UpdateFeed(json: Data(#"{"version":"0.2.0"}"#.utf8)) }
        #expect(throws: (any Error).self) { try UpdateFeed(json: Data("<html>".utf8)) }
    }
}
