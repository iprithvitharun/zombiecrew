import HarmonicCore
import HarmonicDesign
import SwiftUI

/// Beside the front desk: what you want done, in your own words, and the jobs made from it (D62).
struct JobsPanel: View {
    @Environment(Library.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                DirectionsBox()
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Jobs").textStyle(.heading)
                    if library.jobs.isEmpty {
                        Text("None yet. The front desk makes them from your directions, or when you ask for something regular.")
                            .textStyle(.detail)
                    }
                    ForEach(library.jobs) { JobCard(job: $0) }
                }
            }
            .padding(Spacing.m)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// The user's directions. Saving them has the front desk go over its jobs, so it isn't done while they type.
private struct DirectionsBox: View {
    @Environment(Library.self) private var library
    /// What's typed and not saved yet, kept if you go elsewhere or quit.
    @AppStorage(SettingsKey.directionsDraft) private var draft: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Text("Directions").textStyle(.heading)
                Spacer(minLength: 0)
                if draft != nil {
                    Button("Revert") { draft = nil }
                    Button("Save") {
                        library.saveDirections(draft ?? "")
                        draft = nil
                    }
                    .keyboardShortcut("s")
                    .buttonStyle(.borderedProminent)
                } else if library.isReadingDirections {
                    Text("The front desk is reading them").textStyle(.detail)
                }
            }
            .controlSize(.small)
            .frame(minHeight: Metrics.chipHeight)
            Text("What you want done without asking each time. It looks things up and gets them ready. Nothing is sent until you say yes.")
                .textStyle(.detail)
                .fixedSize(horizontal: false, vertical: true)
            TextEditor(text: Binding(get: { draft ?? library.directions }, set: { draft = $0 == library.directions ? nil : $0 }))
                .font(TextStyle.body.font)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 180, maxHeight: 320)
                .overlay(alignment: .topLeading) {
                    if (draft ?? library.directions).isEmpty {
                        Text(Self.example)
                            .foregroundStyle(.tertiary)
                            // Where the editor puts its own first line, and clear of its scroll bar.
                            .padding(.leading, 5)
                            .padding(.trailing, Spacing.l)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .padding(Spacing.s)
                .background(.quinary, in: Shapes.small)
                .accessibilityLabel("Directions")
        }
    }

    private static let example = String(localized: """
        For example:

        Support inbox: weekdays at 9:00 and 15:00.
        Find questions nobody has answered, and draft the replies.

        Code reviews: weekdays at 10:00.
        Check my pull requests for comments. Fix the clear ones.

        Always: three things at most, and keep drafts short.
        """)
}

/// One job: when it runs, and what it's doing or has for you.
private struct JobCard: View {
    @Environment(Library.self) private var library
    let job: Job
    @State private var isRemoving = false

    var body: some View {
        let isLooking = job.rounds.contains { $0.isLooking && library.sessions[$0.id]?.status == .working }
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.s) {
                Text(job.name).textStyle(.bodyStrong).lineLimit(1).help(job.task)
                Spacer(minLength: Spacing.s)
                Menu {
                    if job.isReminder != true {
                        Button("Run Now") { run() }.disabled(isLooking)
                    }
                    if job.schedule != nil {
                        Button(job.isPaused == true ? "Resume" : "Pause") { library.setPaused(job.isPaused != true, job.id) }
                    }
                    if FileManager.default.fileExists(atPath: notes.path) {
                        Button("Open Its Notes") { NSWorkspace.shared.open(notes) }
                    }
                    if job.draftsOn != nil {
                        Button("Ask Me Before Drafts") { library.updateJob(job.id) { $0.askFirst(aboutDrafts: true, aboutPulls: false) } }
                    }
                    if job.updatesPulls == true {
                        Button("Ask Me Before Updating Pull Requests") { library.updateJob(job.id) { $0.askFirst(aboutDrafts: false, aboutPulls: true) } }
                    }
                    Divider()
                    Button("Remove…") { isRemoving = true }
                } label: {
                    Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Run it now, pause it, open its notes, or remove it")
            }
            Text(times).textStyle(.detail).fixedSize(horizontal: false, vertical: true)
            if let may = Library.permissions(of: job) {
                Text("Without asking, it may \(may).").textStyle(.detail).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(job.rounds) { RoundRow(id: $0.id) }
            if job.rounds.isEmpty, let result = job.result {
                Text("Last time: \(result)").textStyle(.detail).lineLimit(3).help(result)
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: Shapes.small)
        .opacity(job.isPaused == true ? 0.6 : 1)
        .confirmationDialog("Remove “\(job.name)”?", isPresented: $isRemoving) {
            Button("Remove", role: .destructive) { library.removeJob(job.id) }
            if job.schedule != nil, job.isPaused != true { Button("Pause Instead") { library.setPaused(true, job.id) } }
        } message: {
            Text(job.isReminder == true ? "You won't be reminded." : "It stops running, and what it has waiting for you closes. Its notes stay.")
        }
    }

    private var notes: URL { AppPaths.folder(ofJob: job.name).appending(path: AppPaths.notesName) }

    private func run() {
        do {
            try library.runNow(job.id)
        } catch {
            library.notice = Notice(message: error.message)
        }
    }

    /// "Weekdays at 10:00 and 14:00. Next today at 14:00."
    private var times: String {
        guard let schedule = job.schedule else { return String(localized: "Only when you ask") }
        let words = schedule.words(
            time: { $0.formatted(date: .omitted, time: .shortened) },
            day: { $0.formatted(.dateTime.weekday().day().month()) })
        let when = words.prefix(1).uppercased() + words.dropFirst()
        if job.isPaused == true { return String(localized: "\(when). Paused.") }
        if job.isFull { return String(localized: "\(when). Goes on when you've answered one of these.") }
        guard case .weekly = schedule, let next = job.nextRun else { return when }
        return String(localized: "\(when). Next \(Self.soon.string(from: next)).")
    }

    /// "today at 14:00", "tomorrow at 10:00", "4 Jan 2027 at 10:00".
    private static let soon: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        formatter.formattingContext = .middleOfSentence
        return formatter
    }()
}

/// One of its rounds: what it's doing, or what it has for you.
private struct RoundRow: View {
    @Environment(Library.self) private var library
    let id: UUID

    var body: some View {
        if let idea = library.idea(id), let session = library.sessions[id] {
            Button { library.open(idea) } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    StatusDot(session.status.display)
                    Text(session.note ?? String(localized: "Open"))
                        .font(TextStyle.detail.font)
                        .foregroundStyle(session.status == .needsYou || session.status == .failed ? session.status.display.color : .secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Open “\(idea.title)”")
        }
    }
}
