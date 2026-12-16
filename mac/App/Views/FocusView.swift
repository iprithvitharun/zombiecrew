import AppKit
import HarmonicCore
import HarmonicDesign
import ResultKit
import SwiftUI
import UniformTypeIdentifiers

/// One session on its own (D24): its terminal gets the room, and its result sits beside it
/// in a pane you can resize or hide.
struct FocusView: View {
    @Environment(Library.self) private var library
    let project: Project
    let idea: Idea
    let session: IdeaSession

    var body: some View {
        HSplitView {
            SessionTerminal(idea: idea, session: session, takesFocus: true)
                .frame(
                    minWidth: Metrics.focusTerminalWidth.min, idealWidth: Metrics.focusTerminalWidth.ideal,
                    maxWidth: .infinity)
            if library.isShowingResult {
                ResultPane(project: project, idea: idea, session: session)
                    .frame(
                        minWidth: Metrics.focusResultWidth.min, idealWidth: Metrics.focusResultWidth.ideal,
                        maxWidth: .infinity)
            }
        }
    }
}

/// The idea's result with one status line below it, or what the agent is doing until there is one.
private struct ResultPane: View {
    let project: Project
    let idea: Idea
    let session: IdeaSession
    @State private var video = VideoLink()

    var body: some View {
        Group {
            if let result = session.result {
                ResultView(result, revision: session.revision, video: video)
            } else {
                WaitingView(project: project, idea: idea, session: session)
            }
        }
        // A band, not an overlay, so the bar never covers the page or the video's own controls.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ResultBar(idea: idea, session: session, video: video)
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.s)
        }
    }
}

/// Status, then what's showing and what you can do with it.
private struct ResultBar: View {
    @Environment(Library.self) private var library
    let idea: Idea
    @Bindable var session: IdeaSession
    let video: VideoLink

    var body: some View {
        HStack(spacing: Spacing.s) {
            StatusDot(session.status.display)
            Text(session.status.display.word).textStyle(.bodyStrong)
            Spacer(minLength: Spacing.l)
            if let result = session.result {
                Text(result.label).textStyle(.mono).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                AskAgentButtons(idea: idea, session: session, result: result, video: video)
                Toggle(isOn: $session.locksResult) {
                    Label("Lock Result", systemImage: session.locksResult ? "lock.fill" : "lock.open")
                }
                .toggleStyle(.button)
                .help(
                    session.locksResult ? "Unlock: show new results as they arrive" : "Lock: keep showing this result")
                Button("Reload", systemImage: "arrow.clockwise") { session.reload() }
                    .help("Reload (⌘R)")
                Button(
                    result.url.isFileURL ? "Show in Finder" : "Open in Browser",
                    systemImage: result.url.isFileURL ? "folder" : "safari"
                ) {
                    if result.url.isFileURL {
                        NSWorkspace.shared.activateFileViewerSelecting([result.url])
                    } else {
                        NSWorkspace.shared.open(result.url)
                    }
                }
                .help(result.url.isFileURL ? "Show in Finder" : "Open in Browser")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.leading, Spacing.m)
        .padding(.trailing, Spacing.s)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .animation(Motion.select, value: session.status)
    }
}

/// Before there's a result: what the agent is doing, in plain words, over the project's backdrop.
private struct WaitingView: View {
    let project: Project
    let idea: Idea
    let session: IdeaSession

    var body: some View {
        ZStack {
            Backdrop(tint: project.tint.color)
            VStack(spacing: Spacing.m) {
                ProjectGlyph(project.glyph, hue: project.tint, size: 32)
                    .padding(.bottom, Spacing.s)
                Text(headline).textStyle(.title).multilineTextAlignment(.center)
                Text("“\(idea.task)”").textStyle(.body).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineLimit(4)
                Text("What it makes shows up here.")
                    .textStyle(.detail)
                    .multilineTextAlignment(.center)
                    .padding(.top, Spacing.s)
            }
            .frame(maxWidth: 420)
            .padding(Spacing.xl)
        }
    }

    private var headline: String {
        let agent = idea.agent.displayName
        if session.isPreparing { return String(localized: "Setting up “\(idea.title)”") }
        switch session.status {
        case .working: return String(localized: "\(agent) is working on it")
        case .needsYou: return String(localized: "\(agent) needs you")
        case .done: return String(localized: "\(agent) is done")
        case .failed: return String(localized: "Something went wrong")
        case .idle:
            return session.isRunning
                ? String(localized: "Ready when you are") : String(localized: "\(agent) isn't running")
        }
    }
}

/// Hands the agent what's in the result pane (D38). Agents read images, not video, so a video gives
/// the paused frame or a contact sheet as a PNG. The path goes into the agent's prompt line, with
/// room to finish the question; nothing is sent until you press Return.
private struct AskAgentButtons: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession
    let result: ResultTarget
    let video: VideoLink
    @State private var isSaving = false

    var body: some View {
        if result.kind == .video {
            Button("Ask About This Frame", systemImage: "camera.viewfinder") { Task { await askAboutFrame() } }
                .help("Save the frame on screen and ask \(idea.agent.displayName) about it")
                .disabled(isSaving)
            Button("Ask About the Whole Video", systemImage: "square.grid.3x3") { Task { await askAboutVideo() } }
                .help("Save frames from the whole video as one image and ask \(idea.agent.displayName) about it")
                .disabled(isSaving)
        } else if result.url.isFileURL,
            UTType(filenameExtension: result.url.pathExtension)?.conforms(to: .image) == true
        {
            Button("Ask About This Image", systemImage: "text.bubble") {
                ask("Look at \(shown(result.url)). ")
            }
            .help("Ask \(idea.agent.displayName) about this image")
        }
    }

    private func askAboutFrame() async {
        isSaving = true
        defer { isSaving = false }
        let time = video.player?.currentTime() ?? .zero
        video.player?.pause()
        do {
            let file = try await FrameGrabber.saveFrame(
                of: result.url, at: time, in: FrameGrabber.folder(in: URL(filePath: idea.copyPath)))
            ask("Look at \(shown(file)), the frame at \(FrameGrabber.stamp(time.seconds)) of \(result.label). ")
        } catch {
            library.notice = Notice(
                message: String(localized: "Couldn't save that frame: \(error.localizedDescription)"))
        }
    }

    private func askAboutVideo() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let sheet = try await FrameGrabber.saveContactSheet(
                of: result.url, in: FrameGrabber.folder(in: URL(filePath: idea.copyPath)))
            // "5 s" reads better than "0:05" for a gap; a minute or more reads as a time.
            let every = sheet.every < 60 ? "\(Int(sheet.every.rounded())) s" : FrameGrabber.stamp(sheet.every)
            ask(
                "Look at \(shown(sheet.file)): \(sheet.frames) frames of \(result.label), one every \(every), "
                    + "each labelled with its time. ")
        } catch {
            library.notice = Notice(
                message: String(localized: "Couldn't read that video: \(error.localizedDescription)"))
        }
    }

    /// Types into the agent's prompt line without pressing Return, and puts the keyboard there.
    private func ask(_ text: String) {
        guard session.isRunning else {
            library.notice = Notice(
                message: String(localized: "\(idea.agent.displayName) isn't running. Start it again first."))
            return
        }
        session.terminal.type(text)
        session.terminal.view.window?.makeFirstResponder(session.terminal.view)
    }

    /// Inside the copy, the path from there, which is shorter and what the agent sees as its folder.
    private func shown(_ file: URL) -> String {
        let copy = URL(filePath: idea.copyPath).standardizedFileURL.path + "/"
        let path = file.standardizedFileURL.path
        return path.hasPrefix(copy) ? String(path.dropFirst(copy.count)) : path
    }
}
