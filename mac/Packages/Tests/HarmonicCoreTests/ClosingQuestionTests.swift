import Foundation
import Testing

@testable import HarmonicCore

@Suite("The question a message ends with (D51)")
struct ClosingQuestionTests {
    @Test(
        "Needs an answer",
        arguments: [
            ("The two layouts are ready.\n\nWhich one should I ship?", "Which one should I ship?"),
            ("Here's the plan.\n\n1. Move the table\n2. Fix the footer\n\nWant me to start?", "Want me to start?"),
            ("The plan is above. Would you like me to start?", "Would you like me to start?"),
            ("Should the button say `Continue?` or `Next`?", "Should the button say Continue? or Next?"),
            ("Should I delete the old folder? It can't be undone.", "Should I delete the old folder?"),
            ("**Two questions:**\n\n1. **Colour:** blue or green?\n2. Is the logo final?", "Is the logo final?"),
            ("Want me to keep the server running, or stop it?", "Want me to keep the server running, or stop it?"),
            ("Sign in to the site, then tell me “done” and I'll carry on.", "Sign in to the site, then tell me “done” and I'll carry on."),
            ("Nothing is published. I'm waiting on your answer about the domain.", "I'm waiting on your answer about the domain."),
            ("Tell me which file you mean and I'll take it out.", "Tell me which file you mean and I'll take it out."),
            // The decision, not the offer beside it.
            ("Should the page be public? And want me to add a link to it?", "Should the page be public?"),
        ])
    func decisions(message: String, question: String) throws {
        let found = try #require(ClosingQuestion(in: message))
        #expect(found.text == question)
        #expect(!found.soundsOptional)
    }

    @Test(
        "Offers more, once the work is done",
        arguments: [
            "The footer is fixed. Want me to commit it?",
            "All tests pass.\n\n**Want me to also update the docs?**",
            "It's live. Would you like a reminder before it expires?",
        ])
    func offers(message: String) throws {
        #expect(try #require(ClosingQuestion(in: message)).soundsOptional)
    }

    @Test(
        "Asks nothing",
        arguments: [
            "Done. The file is in `out/final.mp4`.",
            "Here's a draft:\n\n```\nHi Sam, can you review this today?\n```\n\nSend it when you're ready.",
            "Here's a draft:\n\n> Could we move the call?\n\nIt's not sent.",
            "I changed the label to \"Not sure where to start?\"",
            "The page asks “Are you sure?” before it deletes.",
            "The label is now `Are you sure?`",
            "See https://example.com/search?q=lamp",
            "Next time, open the folder and say \"update the scores\".",
            "A separate check will tell me when the run ends.",
            "It isn't tied to a project, and is waiting for your first prompt.",
            "Should I use tabs? I looked at the other files, and they do.\n\n- Changed the header\n- Changed the footer\n- Changed the menu\n- Changed the tests\n- All of them pass",
            "",
        ])
    func nothing(message: String) {
        #expect(ClosingQuestion(in: message) == nil)
    }
}
