import AgentKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

// The design system has its own display types so it never imports app logic (D13).
// These map domain values onto them.

extension IdeaStatus {
    var display: Status {
        switch self {
        case .working: .working
        case .needsYou: .needsYou
        case .done: .done
        case .failed: .failed
        case .idle: .idle
        }
    }
}

extension Project {
    var glyph: GlyphKind {
        switch kind {
        case .website: .website
        case .video: .video
        case .model3D: .model3D
        case .deck: .deck
        case .folder: .folder
        case .quick: .terminal
        }
    }

    var tint: ProjectHue { ProjectHue(rawValue: hue) ?? .blue }
}

extension IdeaSession {
    /// What the session is doing, in a few words, or nil when there's nothing to say. No clock: Claude
    /// shows its own (D30).
    var note: String? {
        switch status {
        case .working: detail ?? String(localized: "Working")
        case .needsYou: detail ?? String(localized: "Needs you")
        case .done: detail ?? String(localized: "Done")
        case .failed: detail ?? String(localized: "Failed")
        // Closed agents say so on the bar that starts them again.
        case .idle: isAsleep ? String(localized: "Asleep") : isRunning ? detail : nil
        }
    }

    /// One plain line with the status: what it wants, asks or offers.
    var detail: String? {
        switch turn.detail {
        case .asks(let request): request.words
        case .asksInText(let text), .offers(let text), .says(let text): text
        case .waitsForAgents(1): String(localized: "Waiting for an agent")
        case .waitsForAgents(let count): String(localized: "Waiting for \(count) agents")
        case nil: nil
        }
    }
}

extension AgentRequest {
    var words: String {
        switch want {
        case .perform(let work): String(localized: "Wants to \(Self.midSentence(work))")
        case .run(let command): String(localized: "Wants to run \(command)")
        case .runLong(let folder?): String(localized: "Wants to run a long command in \(folder)")
        case .runLong(nil): String(localized: "Wants to run a long command")
        case .edit(let file): String(localized: "Wants to edit \(file)")
        case .read(let file): String(localized: "Wants to read \(file)")
        case .visit(let site): String(localized: "Wants to open \(site)")
        case .use(let tool): String(localized: "Wants to use \(tool)")
        case .approvePlan: String(localized: "Has a plan for you to approve")
        case .answer(let question): question.isEmpty ? String(localized: "Asks you something") : question
        case .message(let message): Self.withoutName(message)
        }
    }

    /// "Write the guide." → "write the guide", but "PDF…" and "iOS…" stay as they are.
    private static func midSentence(_ text: String) -> String {
        let text = text.hasSuffix(".") ? String(text.dropLast()) : text
        guard text.dropFirst().first?.isUppercase != true else { return text }
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    /// "Claude needs your permission" → "Needs your permission": it's always about this session.
    private static func withoutName(_ message: String) -> String {
        for name in ["Claude Code ", "Claude ", "Codex "] where message.hasPrefix(name) {
            let rest = message.dropFirst(name.count)
            return rest.prefix(1).uppercased() + rest.dropFirst()
        }
        return message.isEmpty ? String(localized: "Needs you") : message
    }
}
