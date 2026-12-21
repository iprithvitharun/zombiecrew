import Foundation

extension ResultTarget {
    /// Whether anything still answers at a local address. A dev server ends with the agent that
    /// started it, and its saved address would show an empty page (D45). True for anything else.
    public func isReachable() async -> Bool {
        guard isLocalServer else { return true }
        let port = url.port ?? (url.scheme == "https" ? 443 : 80)
        return await Task.detached { Self.connects(to: port) }.value
    }

    /// Only opens a connection and closes it; nothing is sent. Servers listen on IPv4, IPv6 or both.
    static func connects(to port: Int) -> Bool {
        guard let port = in_port_t(exactly: port) else { return false }
        var v4 = sockaddr_in()
        v4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        v4.sin_family = sa_family_t(AF_INET)
        v4.sin_port = port.bigEndian
        v4.sin_addr.s_addr = inet_addr("127.0.0.1")
        if connects(AF_INET, &v4) { return true }
        var v6 = sockaddr_in6()
        v6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        v6.sin6_family = sa_family_t(AF_INET6)
        v6.sin6_port = port.bigEndian
        v6.sin6_addr = in6addr_loopback
        return connects(AF_INET6, &v6)
    }

    private static func connects<Address>(_ family: Int32, _ address: inout Address) -> Bool {
        let handle = socket(family, SOCK_STREAM, 0)
        guard handle >= 0 else { return false }
        defer { close(handle) }
        var limit = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(handle, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(handle, $0, socklen_t(MemoryLayout<Address>.size)) == 0
            }
        }
    }
}
