import Darwin
import Foundation

/// Something a session's agent left listening on a port, such as a dev server (D56).
public struct RunningServer: Identifiable, Hashable, Sendable {
    /// The process that listens, and when it began, so a reused process ID is never taken for it.
    public let pid: pid_t
    public let startedAt: UInt64
    public let ports: [Int]
    /// "vite", "http.server".
    public let name: String
    public let sessionID: UUID
    /// What it and the processes that belong to it hold, to the nearest 10 MB.
    public let memory: Int
    /// It would stop with its session's agent. One started to run on its own, or whose agent has gone, wouldn't.
    public let needsItsAgent: Bool

    public var id: pid_t { pid }

    public init(
        pid: pid_t, startedAt: UInt64, ports: [Int], name: String, sessionID: UUID, memory: Int, needsItsAgent: Bool
    ) {
        self.pid = pid
        self.startedAt = startedAt
        self.ports = ports
        self.name = name
        self.sessionID = sessionID
        self.memory = memory
        self.needsItsAgent = needsItsAgent
    }
}

/// Finds and stops the servers sessions have running. Everything an agent starts inherits its session's ID in
/// the environment, however far down it is and even after the agent has gone, so nothing else on the Mac is
/// ever listed or stopped.
public enum Servers {
    struct Process {
        let pid: pid_t
        let parent: pid_t
        let startedAt: UInt64
        var session: UUID?
        var arguments: [String] = []
    }

    /// `inbox` tells this copy of the app's sessions from another's. `agents` are the sessions' own processes.
    public static func running(inbox: String, agents: Set<pid_t>) -> [RunningServer] {
        let processes = all(inbox: inbox)
        let children = Dictionary(grouping: processes.values, by: \.parent).mapValues { $0.map(\.pid) }
        return processes.values.compactMap { process -> RunningServer? in
            // Nothing is known of most of them, and nothing needs to be.
            guard process.session != nil || !process.arguments.isEmpty, let session = owner(of: process.pid, in: processes, children: children), !agents.contains(process.pid),
                !isPartOfAgent(process.arguments)
            else { return nil }
            let ports = listeningPorts(of: process.pid)
            guard !ports.isEmpty else { return nil }
            let family = family(of: process.pid, in: processes, children: children, agents: agents)
            let bytes = family.members.reduce(0) { $0 + footprint(of: $1) }
            return RunningServer(
                pid: process.pid, startedAt: process.startedAt, ports: ports, name: name(for: process.arguments),
                sessionID: session, memory: bytes / (10 << 20) * (10 << 20), needsItsAgent: family.hasAgent)
        }
        .sorted { ($0.ports.first ?? 0, $0.pid) < ($1.ports.first ?? 0, $1.pid) }
    }

    /// Stops a server and what runs only for it, politely first.
    public static func stop(_ server: RunningServer, inbox: String, agents: Set<pid_t>) async {
        func members() -> [pid_t] {
            let processes = all(inbox: inbox)
            guard processes[server.pid]?.startedAt == server.startedAt else { return [] }
            let children = Dictionary(grouping: processes.values, by: \.parent).mapValues { $0.map(\.pid) }
            return family(of: server.pid, in: processes, children: children, agents: agents).members
        }
        let asked = members()
        for pid in asked { kill(pid, SIGTERM) }
        for _ in 0..<20 where !members().isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
        for pid in members() where asked.contains(pid) { kill(pid, SIGKILL) }
    }

    // MARK: Who belongs together

    /// The session that started a process. Some tools write over their own arguments, and their environment
    /// with them: then it's whoever is above or right below them.
    static func owner(of pid: pid_t, in processes: [pid_t: Process], children: [pid_t: [pid_t]]) -> UUID? {
        var next: pid_t? = pid
        while let at = next, let process = processes[at] {
            if let session = process.session { return session }
            next = process.parent
        }
        return (children[pid] ?? []).lazy.compactMap { processes[$0]?.session }.first
    }

    /// A server with what it started, and what was only there to start it (`npm exec`, a shell).
    static func family(
        of pid: pid_t, in processes: [pid_t: Process], children: [pid_t: [pid_t]], agents: Set<pid_t>
    ) -> (members: [pid_t], hasAgent: Bool) {
        var top = pid
        let session = owner(of: pid, in: processes, children: children)
        while let parent = processes[top]?.parent, parent > 1, !agents.contains(parent), let above = processes[parent],
            children[parent]?.count == 1, !isPartOfAgent(above.arguments),
            above.session == session || (above.session == nil && isLauncher(above.arguments))
        { top = parent }
        var members: [pid_t] = []
        var queue = [top]
        while let next = queue.popLast() {
            members.append(next)
            queue += children[next] ?? []
        }
        var hasAgent = false
        var next = processes[top]?.parent
        while let at = next, at > 1, !hasAgent {
            hasAgent = agents.contains(at)
            next = processes[at]?.parent
        }
        return (members, hasAgent)
    }

    /// npm and its like write over their own environment, so they don't say whose they are. Nothing else
    /// without the session's ID is ever taken for part of a server: it could be anything on the Mac.
    static func isLauncher(_ arguments: [String]) -> Bool {
        let program = arguments.first?.split(separator: " ").first.map { URL(filePath: String($0)).lastPathComponent }
        return ["npm", "npx", "pnpm", "yarn"].contains(program)
    }

    /// Not a server of yours: the agent itself, and the helpers it runs for its own tools, which come and go with it.
    static func isPartOfAgent(_ arguments: [String]) -> Bool {
        guard let first = arguments.first else { return false }
        let name = URL(filePath: first).lastPathComponent.lowercased()
        // A container's virtual machine isn't a server to stop from here: its own app has to shut it down.
        if ["gvproxy", "vfkit", "podman", "docker", "com.docker.backend", "limactl", "colima"].contains(name) || name.hasPrefix("qemu") {
            return true
        }
        return ["claude", "codex", "deepseek"].contains(name) || first.contains("/claude/versions/")
            || arguments.contains { $0.range(of: #"(^|[^a-z])mcp([^a-z]|$)"#, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// "node …/node_modules/.bin/vite dev" → "vite", "python3 -m http.server" → "http.server".
    static func name(for arguments: [String]) -> String {
        guard let first = arguments.first else { return "server" }
        let program = URL(filePath: first).lastPathComponent
        let runners = ["node", "bun", "deno", "ruby", "php", "perl", "sh", "bash", "zsh", "env", "uv", "java"]
        guard runners.contains(program.lowercased()) || program.lowercased().hasPrefix("python"),
            let script = arguments.dropFirst().first(where: { !$0.hasPrefix("-") && !["run", "exec"].contains($0) })
        else { return program.split(separator: " ").first.map(String.init) ?? program }
        let parts = script.split(separator: "/").map(String.init)
        if let modules = parts.lastIndex(of: "node_modules"), modules + 1 < parts.count {
            let package = parts[modules + 1]
            return package == ".bin" || package.hasPrefix("@") ? parts[min(modules + 2, parts.count - 1)] : package
        }
        guard let file = parts.last else { return program }
        return script.contains("/") || file.hasSuffix(".js") || file.hasSuffix(".mjs") || file.hasSuffix(".ts") || file.hasSuffix(".py")
            ? URL(filePath: file).deletingPathExtension().lastPathComponent : file
    }

    // MARK: Asking macOS

    private static func all(inbox: String) -> [pid_t: Process] {
        let me = getuid()
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var found: [pid_t: Process] = [:]
        var reader = CommandLineReader()
        for pid in pids.prefix(Int(max(count, 0))) where pid > 1 {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == me else { continue }
            var process = Process(
                pid: pid, parent: pid_t(info.pbi_ppid),
                startedAt: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
            if reader.read(pid), reader.value(of: "HARMONIC_INBOX") == inbox {
                process.session = reader.value(of: "HARMONIC_IDEA_ID").flatMap(UUID.init)
            }
            found[pid] = process
        }
        // Only the few that matter are read in full: a session's processes, and what's right around them.
        var near = Set(found.values.filter { $0.session != nil }.map(\.pid))
        for pid in near {
            var next = found[pid]?.parent
            while let at = next, at > 1, near.insert(at).inserted { next = found[at]?.parent }
        }
        for pid in near where found[pid] != nil && reader.read(pid) { found[pid]?.arguments = reader.arguments }
        return found
    }

    /// Reads what a process was started with. One buffer serves for all: macOS wants room for the longest
    /// possible command line, a megabyte, for each.
    struct CommandLineReader {
        private var buffer = [UInt8](repeating: 0, count: 1 << 20)
        private var size = 0

        /// False for a process that's gone or that macOS keeps to itself.
        mutating func read(_ pid: pid_t) -> Bool {
            var name = [CTL_KERN, KERN_PROCARGS2, pid]
            size = buffer.count
            guard sysctl(&name, 3, &buffer, &size, nil, 0) == 0, size > 4 else {
                size = 0
                return false
            }
            return true
        }

        /// The count, the program's path, padding, the arguments, then the environment, each ending in a NUL.
        var arguments: [String] {
            guard size > 4 else { return [] }
            let count = Int(buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
            return buffer[4..<size].split(separator: 0, maxSplits: count + 1, omittingEmptySubsequences: true)
                .dropFirst().prefix(count).map { String(decoding: $0, as: UTF8.self) }
        }

        func value(of variable: String) -> String? {
            let key = Array("\0\(variable)=".utf8)
            return buffer.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress, let hit = memmem(base, size, key, key.count) else { return nil }
                let start = base.distance(to: UnsafeRawPointer(hit)) + key.count
                guard let end = bytes[start..<size].firstIndex(of: 0) else { return nil }
                return String(decoding: bytes[start..<end], as: UTF8.self)
            }
        }
    }

    private static func listeningPorts(of pid: pid_t) -> [Int] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 16)
        let read = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * stride))
        var ports = Set<Int>()
        for file in files.prefix(Int(max(read, 0)) / stride) where file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                info.psi.soi_kind == SOCKINFO_TCP, info.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN
            else { continue }
            ports.insert(Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: info.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport))))
        }
        return ports.sorted()
    }

    /// What Activity Monitor calls Memory, swapped and compressed parts included.
    private static func footprint(of pid: pid_t) -> Int {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? Int(usage.ri_phys_footprint) : 0
    }
}
