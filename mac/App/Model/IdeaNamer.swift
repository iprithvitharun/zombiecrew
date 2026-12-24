import Foundation

/// Names a session until its agent does (D52): Claude and Codex each write a short title after the first
/// message, and that's what its tab says.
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
}
