import Foundation
import HarmonicCore

/// A fresh start (D58): Claude writes down what a new conversation needs to take over, and the new one reads
/// it. The note is kept in the project, in a folder git doesn't see.
public enum Handover {
    static let folderName = ".zombiecrew"

    /// Where the next note for a session goes, with its folder made and kept out of git.
    public static func prepare(in folder: URL, for title: String, at date: Date = .now) async throws -> URL {
        let notes = folder.appending(path: folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        await hide(in: folder)
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd-HHmmss"
        return notes.appending(path: "handover-\(title.slugified)-\(stamp.string(from: date)).md")
    }

    /// Git's own list of what to leave out on this Mac only, so the project's `.gitignore` isn't touched.
    private static func hide(in folder: URL) async {
        guard let path = try? await Shell.git(["rev-parse", "--git-path", "info/exclude"], in: folder) else { return }
        let file = path.hasPrefix("/") ? URL(filePath: path) : folder.appending(path: path)
        let line = "\(folderName)/"
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        guard !text.split(separator: "\n").contains(Substring(line)) else { return }
        // A file that's there but can't be read isn't replaced.
        guard !text.isEmpty || !FileManager.default.fileExists(atPath: file.path)
            || (try? Data(contentsOf: file))?.isEmpty == true
        else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + line + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// Whether the note was really written.
    public static func isWritten(_ note: URL) -> Bool {
        ((try? note.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > 0
    }

    /// What the old conversation is asked. One paragraph, because it's typed into Claude's prompt.
    public static func request(note: URL) -> String {
        """
        Write a handover note: a new conversation takes over from here and knows nothing of this one. Save it \
        as \(note.path) and change nothing else. Keep it under 120 lines, with these parts: what I want, in my \
        own words where they matter, and every standing instruction and preference I gave; what's done and how \
        it was checked; decisions and why, including what was tried and dropped; where things are: exact paths, \
        branches, links and commands that work; what's running in the background, with the command and folder \
        for each, because it stops now; what's next, in order; open questions. Say what you're unsure of. \
        Leave out passwords and keys, and what CLAUDE.md and your memory say, which it gets by itself. If this conversation began from a handover note, carry over what still \
        matters in it. Then end your turn with one short line.
        """
    }

    /// What the new conversation starts with.
    public static func opening(note: URL, transcript: URL?) -> String {
        var text = """
            Carry on from an earlier conversation. Its handover note is \(note.path): read it first, then check \
            it against the files as they are now, because they win where the two differ.
            """
        if let transcript {
            text += """
                 If the note leaves something out, the whole conversation is in \(transcript.path); it's large, so \
                search it instead of reading it all.
                """
        }
        return text + """
             Start again anything the note says was running that's still needed. Don't begin the next steps yet: \
            tell me in a few lines where things stand and what you'd do next.
            """
    }
}
