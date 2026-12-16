import Foundation
import HarmonicCore

/// Finds web servers an idea's agent started, by asking which TCP ports its child processes listen on.
/// No reading of terminal output, so it works whatever the server prints.
public enum ListeningPorts {
    /// Ports listened on by processes below `agent` (the agent itself is skipped), newest process first.
    public static func under(_ agent: pid_t) async -> [Int] {
        guard let table = try? await Shell.run("/bin/ps", ["-Ao", "pid=,ppid="]) else { return [] }
        let descendants = Self.descendants(of: agent, in: table)
        guard !descendants.isEmpty else { return [] }

        let list = descendants.map(String.init).joined(separator: ",")
        // lsof exits with 1 when nothing matches; that's just "no servers".
        guard
            let output = try? await Shell.run(
                "/usr/sbin/lsof", ["-nP", "-a", "-iTCP", "-sTCP:LISTEN", "-p", list, "-Fpn"])
        else { return [] }
        return ports(in: output)
    }

    /// `pid ppid` lines → every process whose ancestry reaches `root`, excluding `root`.
    static func descendants(of root: pid_t, in table: String) -> [pid_t] {
        var children: [pid_t: [pid_t]] = [:]
        for line in table.split(separator: "\n") {
            let fields = line.split(separator: " ").compactMap { pid_t($0) }
            if fields.count == 2 { children[fields[1], default: []].append(fields[0]) }
        }
        var found: [pid_t] = []
        var queue = children[root] ?? []
        while let next = queue.popLast() {
            found.append(next)
            queue += children[next] ?? []
        }
        return found
    }

    /// Parses `lsof -Fpn` output (`p<pid>` then `n<address>:<port>` lines), newest pid first, without repeats.
    static func ports(in output: String) -> [Int] {
        var byProcess: [(pid: Int, port: Int)] = []
        var pid = 0
        for line in output.split(separator: "\n") {
            if line.hasPrefix("p") {
                pid = Int(line.dropFirst()) ?? 0
            } else if line.hasPrefix("n"), let port = line.split(separator: ":").last.flatMap({ Int($0) }) {
                byProcess.append((pid, port))
            }
        }
        var seen = Set<Int>()
        return byProcess.sorted { $0.pid > $1.pid }.map(\.port).filter { seen.insert($0).inserted }
    }
}
