import Foundation

/// Guesses which project a new session is about from what the user types into Harmonic's own
/// task line. It never sees terminal text (D16). The guess shows on the draft as the user types.
/// A session that starts with no project is filed later, by where its work turns out to be (D55).
public enum ProjectMatcher {
    /// The project named in `text`, else `preferred` (the project in view), else nil: no project.
    public static func destination(for text: String, in projects: [Project], preferred: Project?) -> Project? {
        named(in: text, projects: projects, preferred: preferred) ?? preferred
    }

    /// The project whose name or folder name appears in the text as whole words, so "meal planner"
    /// finds meal-planner but "planner" alone doesn't. The longest name wins; a tie goes to `preferred`.
    public static func named(in text: String, projects: [Project], preferred: Project?) -> Project? {
        let haystack = " \(normalized(text)) "
        var best: (project: Project, length: Int)?
        for project in projects where project.kind != .quick {
            if path(of: project.path, isIn: text) { return project }
            let names = [project.name, URL(filePath: project.path).lastPathComponent].map(normalized)
            guard let length = names.filter({ mentions($0, in: haystack) }).map(\.count).max()
            else { continue }
            let wins =
                if let best { length > best.length || (length == best.length && project.id == preferred?.id) } else {
                    true
                }
            if wins { best = (project, length) }
        }
        return best?.project
    }

    /// Whether the text gives a folder's full path, as in "fix the header in ~/Documents/site".
    public static func path(of folder: String, isIn text: String, home: String = NSHomeDirectory()) -> Bool {
        let short = folder.hasPrefix(home + "/") ? "~" + folder.dropFirst(home.count) : folder
        return [folder, short].contains { name in
            text.ranges(of: name).contains { range in
                guard range.upperBound < text.endIndex else { return true }
                let next = text[range.upperBound]
                return !(next.isLetter || next.isNumber || next == "-" || next == "_")
            }
        }
    }

    /// A name of two or more words counts anywhere. A one-word name is often an ordinary word too
    /// ("make a web page" isn't about the project "web"), so it counts only when the text points at
    /// it: "in web" and "the web repo" do, "fix web's header" doesn't.
    static func mentions(_ name: String, in haystack: String) -> Bool {
        guard !name.isEmpty, haystack.contains(" \(name) ") else { return false }
        if name.contains(" ") { return true }
        return pointers.contains { haystack.contains(" \($0) \(name) ") }
            || containers.contains { haystack.contains(" \(name) \($0) ") }
    }

    private static let pointers = ["in", "on", "to", "into", "for", "from", "inside", "within"]
    private static let containers = ["project", "repo", "repository", "folder", "app", "codebase"]

    /// Lowercased, without accents, with every run of other characters made one space:
    /// "Meal_Planner!" → "meal planner".
    static func normalized(_ text: String) -> String {
        text.lowercased().folding(options: .diacriticInsensitive, locale: .current)
            .split { !($0.isLetter || $0.isNumber) }.joined(separator: " ")
    }
}
