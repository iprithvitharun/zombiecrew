import Foundation
import HarmonicCore

/// Something an agent can't go on without: a permission, or an answer to its question (D48, D51).
public struct AgentRequest: Equatable, Sendable {
    public enum Want: Equatable, Sendable {
        /// What a command does, in the agent's own words: "Write the guide and tidy test files".
        case perform(String)
        case run(String)
        /// A command too long to read at a glance, and the folder it runs in.
        case runLong(folder: String?)
        case edit(String)
        case read(String)
        case visit(String)
        case use(String)
        case approvePlan
        case answer(String)
        /// The agent's own words, when that's all there is.
        case message(String)
    }

    public let want: Want
    /// The same for the request and for the tool finishing, so one question's end never hides another.
    /// Nil when the agent only sent a message.
    public let id: Int?

    /// One key answers a permission. A question can have several parts, and ends with its own event.
    var isAnsweredByKey: Bool {
        switch want {
        case .answer, .approvePlan: false
        default: true
        }
    }

    init(_ want: Want, id: Int? = nil) {
        self.want = want
        self.id = id
    }

    /// Claude's `PermissionRequest` hook, which says what it wants as soon as it asks.
    init(permission payload: [String: Any]) {
        let tool = payload["tool_name"] as? String ?? ""
        let input = payload["tool_input"] as? [String: Any] ?? [:]
        func value(_ key: String) -> String? { (input[key] as? String).map(Self.oneLine).flatMap { $0.isEmpty ? nil : $0 } }
        let file = (value("file_path") ?? value("notebook_path") ?? value("path")).map { URL(filePath: $0).lastPathComponent }
        let questions = input["questions"] as? [[String: Any]]
        let want: Want =
            switch tool {
            case "AskUserQuestion": .answer((questions?.first?["question"] as? String).map(Self.oneLine) ?? "")
            case "ExitPlanMode": .approvePlan
            case "Bash": value("description").map(Want.perform) ?? (input["command"] as? String).map(Self.command) ?? .use(tool)
            case "Edit", "Write", "MultiEdit", "NotebookEdit": file.map(Want.edit) ?? .use(tool)
            case "Read", "Glob", "Grep": file.map(Want.read) ?? .use(tool)
            case "WebFetch": value("url").map { .visit(URL(string: $0)?.host() ?? $0) } ?? .use(tool)
            default: .use(Self.toolName(tool))
            }
        self.init(want, id: Self.id(of: payload))
    }

    /// What Codex writes to the terminal when it stops for you, such as "Approval requested: npm test".
    public init(codex message: String) {
        let message = Self.oneLine(message)
        func rest(_ prefix: String) -> String? {
            message.hasPrefix(prefix) ? String(message.dropFirst(prefix.count)) : nil
        }
        if let command = rest("Approval requested: ") {
            self.init(Self.command(command))
        } else if let file = rest("Codex wants to edit ") {
            self.init(.edit(file))
        } else if let server = rest("Approval requested by ") {
            self.init(.use(server))
        } else if message.hasPrefix("Plan mode prompt") {
            self.init(.approvePlan)
        } else if let question = rest("Question: ") {
            self.init(.answer(question))
        } else {
            self.init(.message(message))
        }
    }

    /// Which agent asked, for which tool, with what. Claude adds the answers to the tool's input.
    static func id(of payload: [String: Any]) -> Int {
        var input = payload["tool_input"] as? [String: Any] ?? [:]
        input["answers"] = nil
        input["annotations"] = nil
        let json = (try? JSONSerialization.data(withJSONObject: input, options: .sortedKeys)) ?? Data()
        var hasher = Hasher()
        hasher.combine(payload["agent_id"] as? String)
        hasher.combine(payload["tool_name"] as? String)
        hasher.combine(json)
        return hasher.finalize()
    }

    /// "mcp__claude-in-chrome__navigate" → "claude-in-chrome".
    private static func toolName(_ tool: String) -> String {
        let parts = tool.components(separatedBy: "__")
        return parts.count > 2 && parts[0] == "mcp" ? parts[1] : tool
    }

    /// A short command says it best itself. A script, or several commands in a row, doesn't.
    private static func command(_ text: String) -> Want {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = WorkFolder.destination(of: text).map { URL(filePath: $0).lastPathComponent }
        let rest = folder == nil ? text : text.replacing(#/^cd\s+\S+\s*(&&|;)\s*/#, with: "")
        return rest.count <= 48 && !rest.contains(#/[\n;]|&&/#) && !rest.isEmpty ? .run(oneLine(rest)) : .runLong(folder: folder)
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
