import Foundation

/// Runs short command-line tools (git, lsof, ps) without blocking a thread.
public enum Shell {
    public struct Failure: Error, LocalizedError {
        public let command: String
        public let status: Int32
        public let output: String
        public var errorDescription: String? { output.isEmpty ? "\(command) failed (\(status))." : output }
    }

    /// Runs `executable` and returns its trimmed output. Throws when it exits with a non-zero status.
    /// Pass a `timeout` for anything that might wait on the user, such as a login shell.
    @discardableResult
    public static func run(
        _ executable: String, _ arguments: [String], in directory: URL? = nil, timeout: Duration? = nil
    ) async throws -> String {
        // Output goes to a file, not a pipe, so a chatty tool can never fill the pipe and stall.
        let log = FileManager.default.temporaryDirectory.appending(path: "harmonic-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)

        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardOutput = handle
        process.standardError = handle
        process.standardInput = FileHandle.nullDevice

        let running = Running(process)
        let deadline = timeout.map { limit in
            Task {
                try await Task.sleep(for: limit)
                running.stop()
            }
        }
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        deadline?.cancel()
        try? handle.close()
        let output = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: log)

        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard status == 0 else {
            throw Failure(command: ([executable] + arguments).joined(separator: " "), status: status, output: trimmed)
        }
        return trimmed
    }

    /// Lets the timeout task stop a process. `Process` isn't Sendable, but `terminate()` is safe from any thread.
    private final class Running: @unchecked Sendable {
        private let process: Process
        init(_ process: Process) { self.process = process }
        func stop() { if process.isRunning { process.terminate() } }
    }

    /// Runs `git` through the CLI, so the user's own config, credentials and hooks apply.
    @discardableResult
    public static func git(_ arguments: [String], in directory: URL) async throws -> String {
        try await run("/usr/bin/git", arguments, in: directory)
    }
}
