import AgentKit
import AppKit
import HarmonicCore

/// A session whose Claude is writing a handover note.
struct HandoverRun {
    let note: URL
    /// How often Claude was asked something since. The first is for the note; another is you, carrying on.
    var prompts = 0
}

/// A fresh start (D58): a long conversation is shortened to a summary again and again, and loses detail each
/// time. Claude writes a note for a new conversation, which takes over in the same session and place.
extension Library {
    /// From here on it's suggested on the tile. It's always in the menu.
    private static let manyCompactions = 3

    func canStartFresh(_ idea: Idea) -> Bool {
        // The front desk starts afresh by itself, and a round is short and has notes of its own.
        guard idea.agent == .claude, !idea.isFrontDesks, handovers[idea.id] == nil, helpers[idea.id] == nil, let session = sessions[idea.id]
        else { return false }
        return session.sessionID != nil && session.isBetweenTurns && !session.turn.isPausedByLimit
    }

    func suggestsFreshStart(_ idea: Idea) -> Bool {
        (sessions[idea.id]?.compactions ?? 0) >= Self.manyCompactions && canStartFresh(idea)
    }

    func startFresh(_ idea: Idea) {
        guard canStartFresh(idea), let session = sessions[idea.id] else { return }
        guard session.hasSomethingGoing else { return writeNote(idea.id) }
        // What it started stops with it, so you decide.
        notice = Notice(
            message: String(
                localized:
                    "“\(idea.title)” has a server, task or wake-up going, which stops. The new conversation can start it again from the note."
            ),
            choice: (String(localized: "Fresh Start"), { [weak self] in self?.writeNote(idea.id) }))
    }

    // MARK: The note

    private func writeNote(_ ideaID: UUID) {
        guard let idea = idea(ideaID), canStartFresh(idea) else { return }
        let folder = URL(filePath: idea.isInPlace ? idea.workFolder ?? idea.copyPath : idea.copyPath)
        Task {
            do {
                let note = try await Handover.prepare(in: folder, for: idea.title)
                // You may have typed something meanwhile.
                guard self.idea(ideaID).map(canStartFresh) == true, let session = sessions[ideaID] else { return }
                handovers[ideaID] = HandoverRun(note: note)
                session.answer(Handover.request(note: note))
            } catch {
                notice = Notice(
                    message: String(localized: "Couldn't make a folder for the handover note. \(error.localizedDescription)"))
            }
        }
    }

    func noticeHandover(_ event: HookEvent) {
        guard handovers[event.ideaID] != nil else { return }
        if event.prompt != nil { handovers[event.ideaID]?.prompts += 1 }
        switch event.kind {
        case .done: finishHandover(event.ideaID)
        case .interrupted, .errored, .limited, .started(cleared: true):
            handovers[event.ideaID] = nil
            say(String(localized: "The fresh start was stopped, so the conversation goes on as it was."), about: event.ideaID)
        default: break
        }
    }

    /// The note is there: the new conversation takes over.
    private func finishHandover(_ ideaID: UUID) {
        guard let run = handovers.removeValue(forKey: ideaID), let idea = idea(ideaID), let session = sessions[ideaID] else { return }
        guard run.prompts <= 1 else {
            say(String(localized: "You carried on in the old conversation, so it stays. The note is in \(run.note.path)."), about: ideaID)
            return
        }
        guard Handover.isWritten(run.note) else {
            say(String(localized: "Claude didn't write a handover note, so the conversation goes on as it was."), about: ideaID)
            return
        }
        guard session.isBetweenTurns else {
            // The next thing you're typing would be lost.
            notice = Notice(
                message: String(localized: "The handover note for “\(idea.title)” is ready. A fresh start now loses what you've typed there."),
                choice: (String(localized: "Fresh Start"), { [weak self] in self?.takeOver(ideaID, from: run.note) }))
            return
        }
        takeOver(ideaID, from: run.note)
    }

    /// Stops the old conversation and starts the new one.
    private func takeOver(_ ideaID: UUID, from note: URL) {
        guard let idea = idea(ideaID), let session = sessions[ideaID], session.hasFinished, let old = session.sessionID else { return }
        let opening = Handover.opening(note: note, transcript: transcripts[ideaID]?.file)
        let before = current(idea)
        updateIdea(ideaID) { $0.task = opening }
        session.restart(in: nil) { [weak self] in self?.launch(ideaID, resume: false, name: idea.title) }
        offerUndo(
            String(localized: "“\(idea.title)” carries on in a new conversation, from its handover note"),
            named: String(localized: "Fresh Start")
        ) { [weak self] in self?.goBack(to: old, as: before) }
    }

    /// Undo: the old conversation, as it was. The note stays where it is.
    private func goBack(to conversation: String, as before: Idea) {
        guard idea(before.id) != nil, let session = sessions[before.id] else { return }
        updateIdea(before.id) {
            $0.task = before.task
            $0.title = before.title
            $0.isNamedByUser = before.isNamedByUser
        }
        session.restart(in: conversation, wakesUntil: before.wakesUntil) { [weak self] in self?.launch(before.id, resume: true) }
    }

    private func say(_ message: String, about ideaID: UUID) {
        notice = Notice(message: idea(ideaID).map { "“\($0.title)”: \(message)" } ?? message)
    }
}
