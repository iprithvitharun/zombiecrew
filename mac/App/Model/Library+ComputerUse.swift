import AgentKit
import Foundation
import HarmonicCore

/// A session refused the computer gets it from the one that has it (D54). Only Claude exiting frees it, so
/// a session that has finished is restarted in place: its conversation carries on where it was.
extension Library {
    func freeComputer(_ request: ComputerUse.Request, for caller: Idea) async -> ComputerUse.Answer {
        let known = sessions.values.filter { $0.ideaID != caller.id && $0.hasConversation(request.holder) }
        let running = known.filter(\.isRunning)
        // One session left the conversation with /clear and another resumed it: either could have it.
        guard running.count < 2 else {
            let titles = running.compactMap { idea($0.ideaID)?.title }.map { "“\($0)”" }.joined(separator: " or ")
            return .tell("Either \(titles) has the computer. Tell the user to run /exit in the one that used it last.")
        }
        guard let held = running.first ?? known.first, let holder = idea(held.ideaID) else {
            return .tell(
                "The session that has the computer isn't one of \(AppInfo.name)'s, so \(AppInfo.name) can't free it. Tell the user to run /exit in it: its conversation ID begins with \(request.holder)."
            )
        }
        // It closed, or was restarted for someone else, since the refusal.
        if !held.isRunning || held.startedAt > request.refusedAt { return tryAgain(caller, after: holder) }
        guard held.isBetweenTurns else {
            sessions[caller.id]?.waits(String(localized: "Waiting for “\(holder.title)” to finish with the computer"))
            return .wait(
                "The session “\(holder.title)” has the computer and is still busy after 10 minutes. Do what you can without computer use, or tell the user that you're waiting for it."
            )
        }
        let before = held.startedAt
        guard !held.wouldLoseWork else {
            notice = Notice(
                message: String(
                    localized:
                        "“\(caller.title)” needs the computer. “\(holder.title)” has it, and restarting that to free it would stop something still running there."
                ),
                choice: (String(localized: "Restart"), { [weak self] in
                    // Not if it has been restarted since.
                    if held.startedAt == before { self?.restart(held) }
                }))
            return .tell(
                "The session “\(holder.title)” has the computer. Freeing it would stop something still running there, so \(AppInfo.name) is asking the user. End your turn by asking them to click Restart in \(AppInfo.name)'s sidebar and then tell you to go on."
            )
        }
        // It was only just restarted for this session, and that didn't help.
        if let last = freedComputer[caller.id], last.holder == holder.id, last.at > .now - 120 { return .tell(Self.stillHeld(holder)) }
        restart(held)
        for _ in 0..<100 where held.isRunning && held.startedAt == before { try? await Task.sleep(for: .milliseconds(100)) }
        guard !held.isRunning || held.startedAt != before else { return .wait(Self.stillHeld(holder)) }
        notice = Notice(
            message: String(localized: "Restarted “\(holder.title)” so “\(caller.title)” can use the computer. Its conversation is still there."))
        return tryAgain(caller, after: holder)
    }

    private func restart(_ session: IdeaSession) {
        // Asked again: it may have started something since.
        guard session.isBetweenTurns else { return }
        session.restart { [weak self] in self?.launch(session.ideaID, resume: true) }
    }

    /// Once in two minutes for the same pair, so a session that's refused again doesn't go round in circles.
    private func tryAgain(_ caller: Idea, after holder: Idea) -> ComputerUse.Answer {
        if let last = freedComputer[caller.id], last.holder == holder.id, last.at > .now - 120 { return .tell(Self.stillHeld(holder)) }
        freedComputer[caller.id] = (holder.id, .now)
        sessions[caller.id]?.waits(nil)
        return .tell("\(AppInfo.name) has freed the computer: the session that had it was finished. Call the same tool again now.")
    }

    private static func stillHeld(_ holder: Idea) -> String {
        "The computer is still taken by the session “\(holder.title)”, and restarting it didn't free it. Tell the user to run /exit there."
    }
}
