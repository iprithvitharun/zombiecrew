import AppKit

/// Whether someone is at the Mac: they used the keyboard or the mouse in the last minute, and it isn't locked.
enum Presence {
    static var isAtMac: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        guard session?["CGSSessionScreenIsLocked"] as? Bool != true, let anything = CGEventType(rawValue: ~0) else { return false }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anything) < 60
    }
}
