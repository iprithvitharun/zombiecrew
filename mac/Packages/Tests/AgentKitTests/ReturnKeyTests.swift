import Testing

@testable import AgentKit

/// Return starts an agent working (the tile shows Working). Under Ghostty, agents that turn on the
/// kitty keyboard protocol get Return as `CSI 13 u`, so a plain CR check would miss it.
@Suite struct ReturnKeyTests {
    @Test func plainReturn() {
        #expect(Array("fix it\r".utf8).containsReturn)
    }

    @Test func kittyReturn() {
        #expect([0x1B, 0x5B, 0x31, 0x33, 0x75].containsReturn)
        #expect(Array("\u{1B}[13;1:1u".utf8).containsReturn)
    }

    @Test func promptEdits() {
        #expect(Array("fix it\r".utf8).promptEdit == .submit)
        #expect(Array("f".utf8).promptEdit == .type)
        #expect(Array("\u{1B}[200~pasted\u{1B}[201~".utf8).promptEdit == .type)
        #expect(Array("2".utf8).promptEdit == .choose, "picks from a list")
        #expect(Array("25".utf8).promptEdit == .type)
        #expect([0x03].promptEdit == .clear)
        #expect([0x15].promptEdit == .clear)
        #expect(Array("\u{1B}[A".utf8).promptEdit == nil, "arrows don't type")
        #expect(Array("\u{1B}[I".utf8).promptEdit == nil, "focus reports don't type")
        #expect([UInt8]().promptEdit == nil)
    }

    @Test func otherKeysAreNotReturn() {
        #expect(!Array("13 u".utf8).containsReturn)
        #expect(!Array("\u{1B}[133u".utf8).containsReturn)
        #expect(!Array("hello".utf8).containsReturn)
    }
}
