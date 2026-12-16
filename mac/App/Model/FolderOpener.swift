import AgentKit
import Foundation
import HarmonicCore

/// "Open AB-garden proto": say or type a folder, and it opens as a project (D37). A clear name is
/// matched here, instantly; anything vaguer goes to the user's default agent, which knows their Mac.
@Observable
final class FolderOpener {
    enum Phase: Equatable {
        case typing
        case listening
        /// Waiting on the agent, which was asked about this text.
        case asking(String)
    }

    var text = ""
    var phase = Phase.typing
    /// Why the last try didn't open anything.
    var problem: String?

    @ObservationIgnored private weak var library: Library?
    @ObservationIgnored private let listener = SpeechListener()
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private lazy var candidates = FolderMatcher.candidates(
        home: .homeDirectory, projectPaths: library?.projects.map(\.path) ?? [])

    init(library: Library) {
        self.library = library
    }

    /// Listens until you pause, then opens what you said.
    func listen() async {
        problem = nil
        guard await SpeechListener.requestAccess() else {
            problem = String(
                localized:
                    "\(AppInfo.name) can't hear you. Allow the microphone and speech recognition in System Settings › Privacy & Security."
            )
            return
        }
        do {
            try listener.start(vocabulary: candidates.map(\.lastPathComponent)) { [weak self] heard, isFinal in
                Task { @MainActor in self?.heard(heard, isFinal: isFinal) }
            }
            phase = .listening
        } catch {
            problem = String(
                localized:
                    "Speech recognition on this Mac isn't available for your language. Type the folder's name instead.")
        }
    }

    private func heard(_ words: String, isFinal: Bool) {
        guard phase == .listening else { return }
        if !words.isEmpty { text = words }
        // A pause of a second and a half ends it; so does the recognizer.
        silence?.cancel()
        if isFinal {
            submit()
        } else {
            silence = Task {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                submit()
            }
        }
    }

    /// Typing takes over from listening.
    func stopListening() {
        silence?.cancel()
        listener.stop()
        if phase == .listening { phase = .typing }
    }

    func submit() {
        stopListening()
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let library, !request.isEmpty, asking == nil else { return }
        problem = nil
        if let folder = FolderMatcher.folder(for: request, among: candidates) {
            open(folder)
            return
        }
        guard let agent = library.folderFindingAgent, let executable = agent.path else {
            problem = String(
                localized:
                    "No folder is called that. Try its exact name, or install Claude Code or Codex to ask by description."
            )
            return
        }
        phase = .asking(agent.agent.displayName)
        asking = Task {
            let folder = await FolderFinder.find(request, agent: agent.agent, executable: executable)
            asking = nil
            guard !Task.isCancelled else { return }
            if let folder {
                open(folder)
            } else {
                phase = .typing
                problem = String(
                    localized: "\(agent.agent.displayName) couldn't tell which folder you mean. Try its name.")
            }
        }
    }

    private func open(_ folder: URL) {
        guard let library else { return }
        Task {
            await library.open(folder)
            library.folderOpener = nil
        }
    }

    /// Esc: stops listening and asking, and puts it away.
    func cancel() {
        silence?.cancel()
        listener.cancel()
        asking?.cancel()
        asking = nil
        library?.folderOpener = nil
    }
}
