import Foundation

/// Finds the commands in a line or script for the shell, each as its words with the quotes resolved. It
/// knows enough of the shell to tell `git push` from a note that mentions it, and no more.
struct ShellCommands {
    private(set) var found: [[String]] = []
    /// Programs in other languages that came as text, as in `python3 -c "…"`.
    private(set) var code: [String] = []
    /// The text it puts in files, by the name it gives them, because it can run one of those next.
    private(set) var files: [String: String] = [:]
    /// Every file it sends its output to.
    private(set) var written: [String] = []
    /// Functions of its own. What they do is in `found`.
    private(set) var functions: Set<String> = []
    /// It runs what another command says, as in `curl … | bash`, so that isn't here to be read.
    private(set) var runsUnseen = false
    /// Nested deeper than anyone does by hand, so not all of it was read.
    private(set) var isTooDeep = false

    /// Words of the shell that a command comes after.
    static let keywords: Set<String> = ["then", "do", "else", "elif", "if", "while", "until", "!", "{", "time"]
    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish"]
    /// Stands for what `$(…)` puts in a word. Only running it would tell.
    static let output = "$()"
    static let interpreters: Set<String> = [
        "python", "node", "bun", "deno", "ruby", "perl", "php", "tsx", "ts-node", "lua", "julia", "Rscript",
    ]

    /// A program's name without its folder, its version or what only says that it's for the command line:
    /// `/usr/bin/python3.12` is "python", `wrangler@latest` "wrangler" and `netlify-cli` "netlify".
    static func name(of program: String) -> String {
        let path = program.split(separator: "/").map(String.init)
        // `@railway/cli` is Railway's.
        var name = path.count > 1 && path.last?.prefixMatch(of: /cli(@|$)/) != nil ? path[path.count - 2] : path.last ?? program
        if name.hasPrefix("@") { name.removeFirst() }
        name = String(name.prefix { $0 != "@" })
        if name.wholeMatch(of: /python[\d.]+\*?/) != nil { return "python" }
        for ending in ["-cli", "-tools"] where name.hasSuffix(ending) { name.removeLast(ending.count) }
        return name
    }

    init(_ script: String) { self.init(script, values: ["HOME": URL.homeDirectory.path], depth: 0) }

    private init(_ script: String, values: [String: String], depth: Int) {
        guard depth < 8 else {
            isTooDeep = true
            return
        }
        let reader = ShellReader(script)
        reader.readCommands()
        (code, files, functions, runsUnseen, isTooDeep) = (reader.code, reader.files, reader.functions, reader.runsUnseen, reader.isTooDeep)

        var scripts = reader.scripts
        var values = values
        /// What the variable of a `for` goes through.
        var lists: [String: [String]] = [:]
        for command in reader.found {
            for word in command {
                guard let match = word.prefixMatch(of: /([A-Za-z_]\w*)\+?=/) else { continue }
                values[String(match.output.1)] = Self.expand(String(word[match.range.upperBound...]), values)
            }
            if command.count > 3, command[0] == "for", command[2] == "in" { lists[command[1]] = command[3...].map { Self.expand($0, values) } }
            // `$DEPLOY --prod`, after `DEPLOY="npx vercel"`. A path can have spaces of its own.
            if let at = command.firstIndex(where: { $0.hasPrefix("$") }), command[..<at].allSatisfy({ $0.contains("=") || Self.keywords.contains($0) }) {
                let name = command[at].filter { !"${}".contains($0) }
                let programs = lists[name] ?? values[name].map { [$0] } ?? []
                if !programs.isEmpty {
                    let rest = command[(at + 1)...].map { Self.expand($0, values).shellQuoted }
                    scripts += programs.prefix(20).map { (["/~.".contains($0.first ?? " ") ? $0.shellQuoted : $0] + rest).joined(separator: " ") }
                    continue
                }
            }
            let command = command.map { Self.expand($0, values) }
            if command.first == "function", command.count > 1 { functions.insert(command[1]) }
            found.append(command)
            let given = Self.scripts(in: command)
            scripts += given.filter { $0 != Self.output }
            runsUnseen = runsUnseen || (command.first != "eval" && given.contains { $0.hasPrefix(Self.output) })
            code += Self.code(in: command)
        }
        written = reader.written.map { Self.expand($0, values) }
        for script in scripts {
            let inner = ShellCommands(script, values: values, depth: depth + 1)
            found += inner.found
            written += inner.written
            code += inner.code
            files.merge(inner.files) { $1 }
            functions.formUnion(inner.functions)
            runsUnseen = runsUnseen || inner.runsUnseen
            isTooDeep = isTooDeep || inner.isTooDeep
        }
    }

    /// Puts in what the script itself set earlier. Anything else stays as it's written.
    private static func expand(_ word: String, _ values: [String: String]) -> String {
        guard word.contains("$"), !values.isEmpty else { return word }
        return word.replacing(/\$(?:\{([A-Za-z_]\w*)\}|([A-Za-z_]\w*))/) { match in
            values[String(match.output.1 ?? match.output.2 ?? "")] ?? String(match.output.0)
        }
    }

    /// The scripts a command is given as text: `bash -c "…"`, `eval …`, `trap "…" EXIT`, `alias x="…"`.
    private static func scripts(in command: [String]) -> [String] {
        let start = command.firstIndex { !$0.contains("=") && !keywords.contains($0) && !["builtin", "command"].contains($0) }
        return command.indices.flatMap { index -> [String] in
            let rest = command[(index + 1)...]
            // Up to the first other word, options are the program's own.
            func given(after isFlag: (String) -> Bool) -> [String] {
                rest.prefix { $0.hasPrefix("-") }.firstIndex(where: isFlag).map { Array(command[($0 + 1)...].prefix(1)) } ?? []
            }
            switch name(of: command[index]) {
            // Anywhere else these are only words, as in `grep trap deploy.sh`.
            case "eval" where index == start: return [rest.joined(separator: " ")]
            case "trap" where index == start: return Array(rest.prefix(1))
            case "alias" where index == start: return rest.compactMap { word in word.firstIndex(of: "=").map { String(word[word.index(after: $0)...]) } }
            // Those that run several, or one again and again.
            case "watch", "concurrently", "hyperfine", "start-server-and-test": return rest.filter { $0.contains(" ") }
            case "npx": return given { $0 == "-c" }
            case let name where shells.contains(name): return given(after: isShellFlag)
            default: return []
            }
        }
    }

    static func isShellFlag(_ word: String) -> Bool { word.wholeMatch(of: /-[a-z]*c/) != nil }

    /// The same for other languages: `python3 -c "…"`, `node -e "…"`.
    private static func code(in command: [String]) -> [String] {
        command.indices.compactMap { index in
            guard interpreters.contains(name(of: command[index])), let flag = codeFlag(in: command[(index + 1)...]),
                command.indices.contains(flag + 1)
            else { return nil }
            return command[flag + 1]
        }
    }

    /// Where the option is that code comes after. Behind a script's name, options are for the script.
    static func codeFlag(in arguments: ArraySlice<String>) -> Int? {
        arguments.prefix { !isScript($0) }.firstIndex { $0.wholeMatch(of: /-[a-zA-Z\d.]*[ceE]|-p|--eval|--print|eval/) != nil }
    }

    /// Whether a word names a script, going by how it ends.
    static func isScript(_ word: String) -> Bool {
        let endings: Set = ["sh", "bash", "zsh", "py", "js", "mjs", "cjs", "ts", "mts", "cts", "tsx", "jsx", "rb", "pl", "php", "lua", "jl", "R"]
        return !word.hasPrefix("-") && !word.contains(" ") && endings.contains((word as NSString).pathExtension)
    }
}

/// Reads a script from start to end. What's inside `$(…)` is read on the way, so quotes, notes and brackets in
/// there can't hide what comes after.
private final class ShellReader {
    private(set) var found: [[String]] = []
    /// Scripts that came as text: in backticks, or handed to a shell after `<<`.
    private(set) var scripts: [String] = []
    private(set) var code: [String] = []
    private(set) var files: [String: String] = [:]
    private(set) var written: [String] = []
    private(set) var functions: Set<String> = []
    private(set) var runsUnseen = false
    private(set) var isTooDeep = false

    private let text: [Character]
    private var at = 0
    private static let deepest = 40
    /// How often `((` turned out not to be a sum. Each time costs a look ahead, so there's an end to it.
    private var notSums = 0

    init(_ script: String) { text = Array(script) }

    /// The character this many places further on.
    private subscript(_ offset: Int) -> Character? { at + offset < text.count ? text[at + offset] : nil }

    private struct Command {
        var words: [String] = []
        /// The files after `<` and `>`.
        var input: String?
        var output: String?
        var isPiped = false
    }

    /// Text given to a command after `<<`, up to a line that only says `end`.
    private struct Heredoc {
        let end: String
        let isIndented: Bool
        /// With quotes around its end, nothing in it is run.
        let isLiteral: Bool
        /// Which command of the line it's for.
        let owner: Int
    }

    /// What the word being read is to its command.
    private enum Role { case word, text, input, output, nothing }

    /// Reads to the end, or inside `$(…)` to the bracket that closes it. `asData` is for lists, `x=(a b)`.
    func readCommands(depth: Int = 0, asData: Bool = false) {
        guard depth < Self.deepest else {
            isTooDeep = true
            at = text.count
            return
        }
        var command = Command()
        /// The commands of this line that are done, so what comes after `<<` finds its own.
        var line: [Command] = []
        var heredocs: [Heredoc] = []
        var word: String?
        var role = Role.word
        var open = 0
        /// In `case … esac`, before the bracket: what's compared, not a command.
        var isPattern = false
        var cases = 0

        func add(_ more: String) { word = (word ?? "") + more }
        func endWord() {
            guard let finished = word else { return }
            word = nil
            guard !isPattern else {
                if finished == "esac" { (isPattern, cases) = (false, cases - 1) }
                return
            }
            switch role {
            case .word: command.words.append(finished)
            case .text: hand(finished, to: command.words)
            case .input: command.input = finished
            case .output:
                command.output = finished
                written.append(finished)
            case .nothing: break
            }
            role = .word
            if finished == "in", command.words.dropLast(2).last == "case" {
                endCommand()
                (isPattern, cases) = (true, cases + 1)
            }
        }
        func endCommand() {
            endWord()
            guard !command.words.isEmpty else {
                (command.input, command.output) = (nil, nil)
                return
            }
            if !asData {
                if takesScript(command.words) {
                    if let input = command.input {
                        command.words.append(input)
                    } else if command.isPiped, !heredocs.contains(where: { $0.owner == line.count - 1 }) {
                        // `echo "…" | sh` says it here. What any other command says can't be read.
                        if let before = line.last?.words, ["echo", "printf"].contains(before.first) {
                            hand(before.dropFirst().joined(separator: " "), to: command.words)
                        } else {
                            runsUnseen = true
                        }
                    }
                }
                found.append(command.words)
                if command.words.first == "esac" { cases -= 1 }
            }
            line.append(command)
            command = Command()
        }
        /// The number in `2>` isn't a word.
        func endFileNumber() {
            if word?.allSatisfy(\.isNumber) == true { word = nil }
            endWord()
        }
        /// In `[[ … ]]`, brackets and arrows only compare.
        var isTest: Bool { command.words.contains("[[") && !command.words.contains("]]") }

        while let character = self[0] {
            switch character {
            case "\\":
                if self[1] != "\n" { add(self[1].map(String.init) ?? "") }
                at += 1
            case "'":
                at += 1
                add(readLiteral())
            case "\"":
                at += 1
                add(readText(to: "\"", depth: depth))
            case "$" where self[1] == "'":
                at += 2
                add(readEscaped())
            case "$" where self[1] == "(": add(readOutput(depth: depth))
            case "$" where self[1] == "{": add(readExpansion(depth: depth))
            case "`":
                at += 1
                add(ShellCommands.output)
                readBackticks()
            case "#" where word == nil:
                while let next = self[1], next != "\n" { at += 1 }
            case _ where isTest && "()|<>&".contains(character): add(String(character))
            // `diff <(…) x`
            case "<" where self[1] == "(", ">" where self[1] == "(": add(readOutput(depth: depth))
            case "<" where self[1] == "<" && self[2] == "<":
                endWord()
                at += 2
                role = .text
            case "<" where self[1] == "<":
                endFileNumber()
                at += 2
                if let heredoc = readMark(for: line.count) { heredocs.append(heredoc) }
            // `2>&1` and `&>log` say where the output goes.
            case "<", ">":
                endFileNumber()
                role = character == "<" ? .input : .output
                if self[1] == "&", let next = self[2], next == "-" || next.isNumber { role = .nothing }
                if let next = self[1], ">&|".contains(next) { at += 1 }
            case "&" where self[1] == ">": endWord()
            case "&": endCommand()
            case "|" where isPattern: word = nil
            case "|":
                endCommand()
                if self[1] == "|" { at += 1 } else { command.isPiped = true }
                if self[1] == "&" { at += 1 }
            case "(" where word?.hasSuffix("=") == true:
                at += 1
                readCommands(depth: depth + 1, asData: true)
            case "(" where (command.words + [word].compactMap(\.self)).drop(while: { $0 == "function" }).count == 1 && emptyBrackets() != nil:
                functions.insert(word ?? command.words.last ?? "")
                (word, command, at) = (nil, Command(), emptyBrackets() ?? at)
            case "(" where word != nil:
                // Part of a file's name: `*(N)`, `!(a|b)`.
                while let next = self[0], next != ")" {
                    add(String(next))
                    at += 1
                }
            case "(" where isPattern || (self[1] == "(" && skipSum(from: 2, depth: depth)): break
            case "(":
                endCommand()
                open += 1
            case ")" where isPattern: (word, isPattern) = (nil, false)
            case ")":
                endCommand()
                if open == 0, depth > 0 { return }
                open = max(0, open - 1)
            case "\n":
                endCommand()
                for heredoc in heredocs { read(heredoc, for: line) }
                (heredocs, line) = ([], [])
            case ";":
                endCommand()
                guard cases > 0, let next = self[1], ";&".contains(next) else { break }
                while let next = self[1], ";&".contains(next) { at += 1 }
                isPattern = true
            case _ where character.isWhitespace: endWord()
            default: add(String(character))
            }
            at += 1
        }
        endCommand()
    }

    /// Where the brackets of `f()` end, if nothing is in them.
    private func emptyBrackets() -> Int? {
        text[(at + 1)...].firstIndex { !$0.isWhitespace }.flatMap { text[$0] == ")" ? $0 : nil }
    }

    /// Whether it runs what it's given: a shell, or another language, with no script of its own.
    private func takesScript(_ command: [String]) -> Bool {
        let before = ShellCommands.keywords.union(["env", "nohup", "command", "exec"])
        guard let at = command.firstIndex(where: { !$0.contains("=") && !before.contains($0) }) else { return false }
        let name = ShellCommands.name(of: command[at])
        let rest = command[(at + 1)...]
        if ShellCommands.shells.contains(name) {
            return rest.contains("-s") || rest.allSatisfy { $0.hasPrefix("-") && !ShellCommands.isShellFlag($0) }
        }
        guard ShellCommands.interpreters.contains(name), !["bun", "deno"].contains(name) else { return false }
        guard let first = rest.first(where: { !$0.hasPrefix("-") || $0 == "-" }) else {
            return !rest.contains { ["-m", "-V", "-v", "--version", "--test"].contains($0) } && ShellCommands.codeFlag(in: rest) == nil
        }
        return first == "-"
    }

    /// Text for a command that runs it.
    private func hand(_ text: String, to command: [String]) {
        let names = Set(command.map(ShellCommands.name))
        if !names.isDisjoint(with: ShellCommands.shells) {
            scripts.append(text)
        } else if !names.isDisjoint(with: ShellCommands.interpreters) {
            code.append(text)
        }
    }

    // Each of these begins on the first character inside, and ends on the one that closes it.

    private func readLiteral() -> String {
        let start = at
        while let character = self[0], character != "'" { at += 1 }
        return String(text[start..<min(at, text.count)])
    }

    /// `$'…'`, where a backslash can come before a quote.
    private func readEscaped() -> String {
        var result = ""
        while let character = self[0], character != "'" {
            if character == "\\" {
                at += 1
                result.append(self[0] == "n" ? "\n" : self[0] == "t" ? "\t" : self[0] ?? " ")
            } else {
                result.append(character)
            }
            at += 1
        }
        return result
    }

    /// Text where commands still run: in double quotes, or after `<<`, which has no `end`.
    private func readText(to end: Character?, depth: Int) -> String {
        var result = ""
        while let character = self[0], character != end {
            switch character {
            case "\\":
                // Before most characters a backslash is only itself, as in "\d+".
                if let next = self[1], next != "\n" { result += "$`\"\\".contains(next) ? String(next) : "\\" + String(next) }
                at += 1
            case "$" where self[1] == "(": result += readOutput(depth: depth)
            case "$" where self[1] == "{": result += readExpansion(depth: depth)
            case "`":
                at += 1
                result += ShellCommands.output
                readBackticks()
            default: result.append(character)
            }
            at += 1
        }
        return result
    }

    private func readBackticks() {
        var script = ""
        while let character = self[0], character != "`" {
            // An inner pair has a backslash before each.
            if character == "\\", self[1] == "`" { at += 1 }
            script.append(self[0] ?? " ")
            at += 1
        }
        scripts.append(script)
    }

    // These begin on the character before the bracket.

    /// `$(…)` and `<(…)` put what their commands say in a word, and `$((…))` a number.
    private func readOutput(depth: Int) -> String {
        if self[0] == "$", self[2] == "(", skipSum(from: 3, depth: depth) { return "0" }
        at += 2
        readCommands(depth: depth + 1)
        return ShellCommands.output
    }

    /// `${x:-…}`, which can hold anything, also commands.
    private func readExpansion(depth: Int) -> String {
        var result = "${"
        at += 2
        while let character = self[0], character != "}" {
            switch character {
            case "\\":
                at += 1
                result.append(self[0] ?? " ")
            case "$" where self[1] == "(" && depth < Self.deepest: result += readOutput(depth: depth + 1)
            case "$" where self[1] == "{" && depth < Self.deepest: result += readExpansion(depth: depth + 1)
            case "`":
                at += 1
                readBackticks()
            default: result.append(character)
            }
            at += 1
        }
        return result + "}"
    }

    /// `((…))` is a sum, where only the commands in `$(…)` count. If it turns out to be brackets in brackets, it's
    /// read again as that.
    private func skipSum(from offset: Int, depth: Int) -> Bool {
        guard notSums < 20 else { return false }
        let (start, seen) = (at, (found.count, scripts.count, code.count))
        at += offset
        var open = 0
        scan: while let character = self[0], !"\n\"'".contains(character) {
            switch character {
            case "$" where self[1] == "(" && depth < Self.deepest: _ = readOutput(depth: depth + 1)
            case "(": open += 1
            case ")" where open > 0: open -= 1
            case ")":
                guard self[1] == ")" else { break scan }
                at += 1
                return true
            default: break
            }
            at += 1
        }
        notSums += 1
        at = start
        (found, scripts, code) = (Array(found.prefix(seen.0)), Array(scripts.prefix(seen.1)), Array(code.prefix(seen.2)))
        return false
    }

    // MARK: Heredocs

    /// The word after `<<`. Ends on its last character. In `$[ 1 << 2 ]` it isn't one.
    private func readMark(for owner: Int) -> Heredoc? {
        let isIndented = self[0] == "-"
        if isIndented { at += 1 }
        while self[0] == " " { at += 1 }
        var end = ""
        var isLiteral = false
        while let character = self[0], !character.isWhitespace, !";&|<>()".contains(character) {
            if "'\"\\".contains(character) { isLiteral = true } else { end.append(character) }
            at += 1
        }
        at -= 1
        guard !end.allSatisfy(\.isNumber) || isLiteral else { return nil }
        return Heredoc(end: end, isIndented: isIndented, isLiteral: isLiteral, owner: owner)
    }

    /// Its text, from the line after the one `at` is at the end of.
    private func read(_ heredoc: Heredoc, for line: [Command]) {
        var lines: [String] = []
        while at + 1 < text.count {
            let start = at + 1
            at = start
            while let character = self[0], character != "\n" { at += 1 }
            let line = String(text[start..<at])
            if (heredoc.isIndented ? String(line.drop { $0 == "\t" }) : line) == heredoc.end { break }
            lines.append(line)
        }
        let body = lines.joined(separator: "\n")
        if line.indices.contains(heredoc.owner) {
            let owner = line[heredoc.owner]
            if line.indices.contains(heredoc.owner + 1), line[heredoc.owner + 1].isPiped, takesScript(line[heredoc.owner + 1].words) {
                // `cat <<END | python3 -`
                hand(body, to: line[heredoc.owner + 1].words)
            } else if let file = owner.output ?? (owner.words.first == "tee" ? owner.words.last : nil) {
                files[file] = body
            } else {
                hand(body, to: owner.words)
            }
        }
        guard !heredoc.isLiteral else { return }
        let reader = ShellReader(body)
        _ = reader.readText(to: nil, depth: 1)
        found += reader.found
        written += reader.written
        scripts += reader.scripts
        code += reader.code
        runsUnseen = runsUnseen || reader.runsUnseen
        isTooDeep = isTooDeep || reader.isTooDeep
    }
}
