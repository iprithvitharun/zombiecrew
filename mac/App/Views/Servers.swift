import AgentKit
import HarmonicDesign
import SwiftUI

/// The servers one session has running, on its tile: open one, or stop it (D56).
struct ServersButton: View {
    @Environment(Library.self) private var library
    let ideaID: UUID

    var body: some View {
        let servers = library.servers.filter { $0.sessionID == ideaID }
        if let first = servers.first {
            Menu {
                ForEach(servers) { server in
                    Section("\(server.name) · \(server.size)") {
                        ForEach(server.ports, id: \.self) { port in
                            Button("Open localhost:\(String(port))") { server.open(port) }
                        }
                        Button("Stop \(server.name)") { library.stop(server) }
                            .disabled(library.stoppingServers.contains(server.pid))
                    }
                }
            } label: {
                Text(servers.count == 1 ? ":\(String(first.ports[0]))" : String(localized: "\(servers.count) servers"))
                    .font(TextStyle.detail.font)
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Servers this session has running")
        }
    }
}

/// Every server any session left running, and what they hold, at the bottom of the sidebar. They cost far
/// more than sessions do, and go on after the session that started them is closed.
struct ServersRow: View {
    @Environment(Library.self) private var library
    @State private var isOpen = false

    var body: some View {
        let servers = library.servers
        if !servers.isEmpty {
            Button { isOpen.toggle() } label: {
                HStack(spacing: Spacing.s) {
                    Image(systemName: "server.rack").foregroundStyle(.secondary).frame(width: 16)
                    Text(servers.count == 1 ? String(localized: "1 server") : String(localized: "\(servers.count) servers"))
                    Spacer(minLength: Spacing.s)
                    Text(servers.reduce(0) { $0 + $1.memory }.formatted(.byteCount(style: .memory)))
                        .textStyle(.detail).monospacedDigit()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.s)
            .help("Servers your sessions have running, and the memory they use")
            .popover(isPresented: $isOpen, arrowEdge: .trailing) { ServerList() }
        }
    }
}

private struct ServerList: View {
    @Environment(Library.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(library.servers) { server in
                HStack(spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: "\(server.name) · localhost:\(server.ports.map(String.init).joined(separator: ", "))").lineLimit(1)
                        Text(detail(of: server)).textStyle(.detail).lineLimit(1)
                    }
                    Spacer(minLength: Spacing.l)
                    Text(server.size).textStyle(.detail).monospacedDigit()
                    Button("Open") { server.open(server.ports[0]) }
                    Button("Stop") { library.stop(server) }
                        .disabled(library.stoppingServers.contains(server.pid))
                        .help("Stops it. Its files stay as they are.")
                }
                .controlSize(.small)
                .padding(.vertical, Spacing.xs)
            }
        }
        .padding(Spacing.m)
        .frame(width: 420)
    }

    private func detail(of server: RunningServer) -> String {
        let title = library.title(of: server)
        return library.idea(server.sessionID) == nil ? String(localized: "\(title) (closed)") : title
    }
}

extension RunningServer {
    var size: String { memory.formatted(.byteCount(style: .memory)) }

    @MainActor func open(_ port: Int) {
        guard let url = URL(string: "http://localhost:\(port)") else { return }
        NSWorkspace.shared.open(url)
    }
}
