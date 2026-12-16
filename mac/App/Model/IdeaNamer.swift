import Foundation
import FoundationModels

/// Names ideas for their tabs. A quick guess appears instantly; Apple's on-device model then
/// suggests a better name, offline and free, when it's available.
nonisolated enum IdeaNamer {
    private static let filler: Set<String> = [
        "make", "add", "try", "create", "build", "please", "a", "an", "the", "let's", "lets", "can", "you",
    ]
    private static let stops: Set<String> = ["with", "for", "to", "in", "on", "so", "that", "and", "which", "using"]

    /// What a session started without a task is called until its first prompt names it.
    static let blankTitle = String(localized: "New session")

    /// "Add a pricing table with three plans" → "Pricing table".
    static func quickTitle(for task: String) -> String {
        let words = task.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }
        let meaningful = words.drop { filler.contains($0.lowercased()) }.prefix { !stops.contains($0.lowercased()) }
        let title = meaningful.prefix(3).joined(separator: " ")
        guard let first = title.first else { return "New idea" }
        return first.uppercased() + title.dropFirst()
    }

    /// A 2–4 word title from the on-device model, or nil when it's unavailable or slower than 4 seconds.
    static func title(for task: String) async -> String? {
        guard !task.isEmpty, SystemLanguageModel.default.isAvailable else { return nil }
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let session = LanguageModelSession(
                    instructions:
                        "You name tabs in a Mac app. Reply with only a 2 to 4 word title in sentence case for the task. No quotes and no full stop."
                )
                guard let reply = try? await session.respond(to: task).content else { return nil }
                let title = reply.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                guard let first = title.first, (1...5).contains(title.split(separator: " ").count) else { return nil }
                return first.uppercased() + title.dropFirst()
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(4))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
