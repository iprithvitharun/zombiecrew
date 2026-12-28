import Foundation

/// Finds the commands in a line or script for the shell, each as its words with the quotes resolved. It
/// knows enough of the shell to tell `git push` from a note that mentions it, and no more.
struct ShellCommands {
    private(set) var found: [[String]] = []

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish"]

    init(_ script: String, depth: Int = 0) {
        // Deeper than anyone nests them by hand.
        guard depth < 8 else { return }
        let text = Array(script)
        var at = 0
        var words: [String] = []
        var word: String?
        var inner: [String] = []
        /// Heredocs whose text begins on the next line.
        var pending: [(end: String, isIndented: Bool, isScript: Bool)] = []

        func endWord() {
            if let finished = word { words.append(finished) }
            word = nil
        }
        func endCommand() {
            endWord()
            if !words.isEmpty { found.append(words) }
            words = []
        }
        /// `$(…)`, with `at` on its first character inside. Leaves `at` on the closing one.
        func takeSubstitution() {
            var open = 1
            let start = at
            while at < text.count {
                if text[at] == "(" { open += 1 } else if text[at] == ")" { open -= 1 }
                if open == 0 { break }
                at += 1
            }
            inner.append(String(text[start..<min(at, text.count)]))
        }
        func takeBackticks() {
            let start = at
            while at < text.count, text[at] != "`" { at += text[at] == "\\" ? 2 : 1 }
            inner.append(String(text[start..<min(at, text.count)]))
        }

        while at < text.count {
            let character = text[at]
            let next = at + 1 < text.count ? text[at + 1] : nil
            switch character {
            case "\\":
                if next != "\n" { word = (word ?? "") + (next.map(String.init) ?? "") }
                at += 1
            case "'":
                word = word ?? ""
                at += 1
                while at < text.count, text[at] != "'" {
                    word?.append(text[at])
                    at += 1
                }
            case "\"":
                word = word ?? ""
                at += 1
                while at < text.count, text[at] != "\"" {
                    if text[at] == "\\", at + 1 < text.count {
                        at += 1
                        word?.append(text[at])
                    } else if text[at] == "$", at + 1 < text.count, text[at + 1] == "(" {
                        at += 2
                        takeSubstitution()
                    } else if text[at] == "`" {
                        at += 1
                        takeBackticks()
                    } else {
                        word?.append(text[at])
                    }
                    at += 1
                }
            case "$" where next == "(":
                word = word ?? ""
                at += 2
                takeSubstitution()
            case "`":
                word = word ?? ""
                at += 1
                takeBackticks()
            case "#" where word == nil:
                while at + 1 < text.count, text[at + 1] != "\n" { at += 1 }
            case "<" where next == "<" && (at + 2 >= text.count || text[at + 2] != "<"):
                endWord()
                at += 2
                let isIndented = at < text.count && text[at] == "-"
                if isIndented { at += 1 }
                while at < text.count, text[at] == " " { at += 1 }
                var end = ""
                while at < text.count, !text[at].isWhitespace, !";&|<>()".contains(text[at]) {
                    if !"'\"\\".contains(text[at]) { end.append(text[at]) }
                    at += 1
                }
                at -= 1
                let program = words.first { !$0.contains("=") }.map { ($0 as NSString).lastPathComponent } ?? ""
                pending.append((end, isIndented, Self.shells.contains(program)))
            case "\n":
                endCommand()
                for heredoc in pending {
                    var body: [String] = []
                    while at + 1 < text.count {
                        let start = at + 1
                        at = start
                        while at < text.count, text[at] != "\n" { at += 1 }
                        let line = String(text[start..<at])
                        if (heredoc.isIndented ? String(line.drop { $0 == "\t" }) : line) == heredoc.end { break }
                        body.append(line)
                    }
                    if heredoc.isScript { inner.append(body.joined(separator: "\n")) }
                }
                pending = []
            case ";", "&", "|", "(", ")": endCommand()
            case "<", ">": endWord()
            case _ where character.isWhitespace: endWord()
            default: word = (word ?? "") + String(character)
            }
            at += 1
        }
        endCommand()
        for script in inner { found += ShellCommands(script, depth: depth + 1).found }
        // A shell that's handed its script as text.
        for command in found {
            for script in Self.scripts(in: command) { found += ShellCommands(script, depth: depth + 1).found }
        }
    }

    /// The script in `bash -c "…"` or `eval …`.
    private static func scripts(in command: [String]) -> [String] {
        command.indices.compactMap { index in
            let program = (command[index] as NSString).lastPathComponent
            let rest = command[(index + 1)...]
            if program == "eval" { return rest.joined(separator: " ") }
            guard shells.contains(program), let flag = rest.firstIndex(where: { $0.wholeMatch(of: /-[a-z]*c/) != nil }),
                command.indices.contains(flag + 1)
            else { return nil }
            return command[flag + 1]
        }
    }
}
