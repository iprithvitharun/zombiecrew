import Foundation

/// Whose words a session is acting on (D63). That's settled for each turn: a yes is over when its turn is.
///
/// What you type while Claude works is read after its next tool. If it's writing its last words, it begins a turn of its
/// own, and Claude doesn't say so (2.1.358).
public struct TurnVoice: Equatable, Sendable {
    public typealias Voice = AgentLauncher.Voice

    public enum Change: Equatable, Sendable {
        /// It has read something new, and goes on from that.
        case asked
        /// Its turn is over, and this is whose words it was about.
        case ended(Voice)
    }

    private struct Words: Equatable, Sendable {
        let voice: Voice
        let saidAt: Date
    }

    /// Whose words this turn is about. Between turns, nobody's.
    public private(set) var voice = Voice.app
    public private(set) var isInTurn = false
    /// The turn began because something it started has ended, not because anyone spoke.
    public private(set) var isOnNews = false
    /// When what it was last asked was said, and the last thing you said.
    public private(set) var askedAt = Date.distantPast
    public private(set) var heardUserAt = Date.distantPast
    /// Whose words came last, whether or not it has read them.
    public private(set) var lastVoice = Voice.app

    private var turn: String?
    private var beganAt = Date.distantPast
    private var waiting: [Words] = []
    /// A usage limit stopped it, and it goes on with these words when that resets.
    private var stopped: Voice?
    /// Whose words it was acting on when it started something that goes on by itself.
    private var started: [String: Voice] = [:]
    private var agents: Set<String> = []

    public init() {}

    /// Whose words one of Claude's own agents is acting on: those of the turn that started it, whatever Claude does now.
    public func voice(of agent: String?) -> Voice {
        guard let agent else { return voice }
        if let voice = started[agent] { return voice }
        // Nobody has mentioned it, so someone waits for it: Claude, or another agent that may not send.
        return agents.contains { started[$0]?.canSend == false } ? .app : voice
    }

    public mutating func hear(_ event: HookEvent, isTyped: Bool, at now: Date = .now) -> Change? {
        // What's said during a turn comes with its ID, and so does what's said in the moment it ends.
        let isNew = !isInTurn || (event.turn != nil && event.turn != turn)
        switch event.kind {
        case .working(byUser: true):
            lastVoice = AgentLauncher.voice(of: event.prompt, isTyped: isTyped)
            waiting.append(Words(voice: lastVoice, saidAt: now))
            guard isNew else { return nil }
            begin(event.turn == turn ? nil : event.turn, at: now)
            return read()
        case .working(byUser: false):
            let id = event.running.first?.id
            if let id { agents.remove(id) }
            // In the middle of a turn it's only something that ended meanwhile.
            guard isNew else { return nil }
            begin(event.turn, id.flatMap { started[$0] } ?? .app, isOnNews: true, at: now)
        case .goesOn:
            begin(event.turn ?? turn, stopped ?? .app, isOnNews: stopped == nil || isOnNews, at: now)
        case .usedTool(_, byItself: false):
            note(event.running, for: voice(of: event.agent))
        case .usedTool:
            if !isInTurn { begin(event.turn, .app, isOnNews: true, at: now) }
            turn = event.turn ?? turn
            note(event.running, for: voice)
            return waiting.isEmpty ? nil : read()
        case .limited:
            (stopped, voice, isInTurn) = (isInTurn ? voice : stopped, .app, false)
        case .done, .waitingForAgents:
            note(event.running, for: voice)
            agents = Set(event.running.filter(\.isAgent).map(\.id))
            return end()
        case .interrupted, .errored: return end()
        // It has been at its prompt for a minute, so a turn it didn't end, such as in an older Claude, is over.
        case .atPrompt where isInTurn && beganAt.timeIntervalSince(now) < -30:
            waiting = []
            return end()
        case .started(cleared: true):
            waiting = []
            _ = end()
        default: break
        }
        return nil
    }

    /// Goes on with what was said as it wrote its last words. False when that's nothing.
    public mutating func readsOn(at now: Date = .now) -> Bool {
        guard !isInTurn, !waiting.isEmpty else { return false }
        begin(nil, at: now)
        _ = read()
        return true
    }

    /// What it was told is done with, so nothing can be sent any more, also by what it started.
    public mutating func lock() {
        (voice, stopped) = (.app, nil)
        started = started.mapValues { _ in .app }
    }

    private mutating func begin(_ turn: String?, _ voice: Voice = .app, isOnNews: Bool = false, at now: Date) {
        (self.turn, self.voice, self.isOnNews) = (turn, voice, isOnNews)
        (isInTurn, beganAt) = (true, now)
    }

    private mutating func read() -> Change {
        // Together they may do what each of them may.
        voice = waiting.first { !$0.voice.canSend }?.voice ?? waiting.last?.voice ?? .app
        askedAt = waiting.first?.saidAt ?? askedAt
        heardUserAt = waiting.last { $0.voice != .app }?.saidAt ?? heardUserAt
        (waiting, isOnNews, stopped) = ([], false, nil)
        return .asked
    }

    private mutating func end() -> Change {
        let voice = voice
        (self.voice, isInTurn, isOnNews, stopped) = (.app, false, false, nil)
        return .ended(voice)
    }

    private mutating func note(_ running: [HookEvent.Running], for voice: Voice) {
        for one in running {
            if started[one.id] == nil { started[one.id] = voice }
            if one.isAgent { agents.insert(one.id) }
        }
    }
}
