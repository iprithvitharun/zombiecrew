import AgentKit
import AppKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

/// The search field, always in the toolbar (D49). Click it or press ⌘K; the list opens under it.
struct SearchField: View {
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var search = library.search
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            KeyboardField(text: $search.query, isActive: search.isOpen) { key in
                switch key {
                // Already open when ⌘K or the menu gave it the keyboard, maybe on Closed.
                case .focus: if !search.isOpen { search.open() }
                case .type: search.typed()
                case .leave, .escape: search.close()
                case .submit: if let item = search.target { search.choose(item) }
                case .down: search.move(1)
                case .up: search.move(-1)
                case .tab: search.nextFilter()
                }
            }
            if search.isOpen {
                microphone(search)
            } else {
                Text(verbatim: "⌘K").textStyle(.detail).accessibilityHidden(true)
            }
        }
        .padding(.leading, Spacing.m)
        .padding(.trailing, Spacing.s)
        .frame(width: Metrics.searchFieldWidth, height: Metrics.searchFieldHeight)
        .contentShape(.rect)
        .onTapGesture { search.open() }
        .help("Find a session, a closed one, a project or a folder (⌘K)")
    }

    private func microphone(_ search: Search) -> some View {
        let isListening = search.dictation.phase == .listening
        return Button(isListening ? "Stop Listening" : "Dictate", systemImage: isListening ? "mic.fill" : "mic") {
            search.toggleDictation()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(isListening ? Color.accentColor : Color.secondary)
        .pulse(search.dictation.phase != .off)
        .help(isListening ? "Stop listening" : "Say what you're looking for")
    }
}

/// What search found, under the field: headed sections, two lines a row, and when on the right.
struct SearchResults: View {
    @Environment(Library.self) private var library

    var body: some View {
        let search = library.search
        let sections = search.sections
        let target = search.target?.id
        VStack(alignment: .leading, spacing: 0) {
            filters(search)
            Divider()
            if let message = message(search, isEmpty: sections.isEmpty) {
                message.textStyle(.detail).padding(Spacing.m)
            }
            if !sections.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(sections) { section in
                                heading(section, search)
                                ForEach(section.items) { item in
                                    SearchRow(item: item, search: search, isHighlighted: item.id == target)
                                        .id(item.id)
                                        .onTapGesture { search.choose(item) }
                                }
                            }
                        }
                        .padding(Spacing.s)
                    }
                    // A new search is a new list, from the top. Kept between searches, a row that was
                    // already listed stayed unlit when it became the one Return opens.
                    .id("\(search.filter) \(search.query)")
                    .frame(maxHeight: Metrics.searchListMaxHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: search.highlighted) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
        }
        .frame(width: Metrics.searchListWidth)
        // Solid, not glass: there's small text on it, and busy terminals under it.
        .background(Color(nsColor: .windowBackgroundColor), in: Shapes.card)
        .clipShape(Shapes.card)
        .overlay { Shapes.card.strokeBorder(Color(nsColor: .separatorColor)) }
        .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
    }

    private func filters(_ search: Search) -> some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Search.Filter.allCases, id: \.self) { filter in
                let isOn = search.filter == filter
                Button {
                    search.filter = filter
                } label: {
                    HStack(spacing: Spacing.xs) {
                        Text(name(of: filter)).textStyle(isOn ? .bodyStrong : .body)
                        if let count = count(of: filter, in: search) {
                            Text("\(count)").textStyle(.detail).monospacedDigit()
                        }
                    }
                    .padding(.horizontal, Spacing.m)
                    .frame(height: Metrics.chipHeight)
                    .background { if isOn { Capsule().fill(.primary.opacity(0.15)) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: Spacing.s)
            KeyCap("tab")
        }
        .padding(Spacing.s)
    }

    private func name(of filter: Search.Filter) -> LocalizedStringKey {
        switch filter {
        case .all: "All"
        case .open: "Open"
        case .closed: "Closed"
        }
    }

    private func count(of filter: Search.Filter, in search: Search) -> Int? {
        switch filter {
        case .all: nil
        case .open: search.openCount
        case .closed: search.closedCount
        }
    }

    private func heading(_ section: Search.Section, _ search: Search) -> some View {
        HStack {
            Text(section.title)
                .font(TextStyle.label.font)
                .foregroundStyle(section.isUrgent ? Status.needsYou.color : Color.secondary)
            Spacer()
            if let total = section.total {
                Button("Show all \(total)") { search.filter = .closed }
                    .buttonStyle(.link)
                    .textStyle(.detail)
            }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.top, Spacing.m)
        .padding(.bottom, Spacing.xs)
    }

    /// What the microphone or an agent is doing, or that nothing was found.
    private func message(_ search: Search, isEmpty: Bool) -> Text? {
        if let problem = search.dictation.problem ?? search.problem { return Text(problem) }
        if let agent = search.asking { return Text("Asking \(agent) which folder you mean…") }
        switch search.dictation.phase {
        case .preparing: return Text("Getting ready to listen…")
        case .listening: return Text("Listening. Pause when you're done.")
        case .off: return isEmpty ? Text("Nothing found.") : nil
        }
    }
}

private struct SearchRow: View {
    @Environment(Library.self) private var library
    let item: Search.Item
    let search: Search
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            icon.frame(width: Metrics.searchIconWidth)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).textStyle(.body).lineLimit(1)
                Text(detail).textStyle(.detail).lineLimit(1)
            }
            Spacer(minLength: Spacing.m)
            if let time { Text(time).textStyle(.detail).monospacedDigit().fixedSize() }
        }
        .padding(.horizontal, Spacing.s)
        .frame(height: Metrics.searchRowHeight)
        .background { if isHighlighted { Shapes.small.fill(Color.accentColor.opacity(0.35)) } }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isHighlighted ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var icon: some View {
        switch item {
        case .session(let idea, _): StatusDot(library.sessions[idea.id]?.status.display ?? .idle)
        case .closed: Image(systemName: "arrow.uturn.backward").foregroundStyle(.secondary)
        case .conversation: Image(systemName: "terminal").foregroundStyle(.secondary)
        case .project(let project): ProjectGlyph(project.glyph, hue: project.tint)
        case .folder: Image(systemName: "folder").foregroundStyle(.secondary)
        case .ask: Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.secondary)
        }
    }

    private var title: String {
        switch item {
        case .session(let idea, _): idea.title
        case .closed(let closed, _): closed.idea.title
        case .conversation(let conversation): conversation.title
        case .project(let project): project.name
        case .folder(let folder): folder.lastPathComponent
        case .ask(let agent): String(localized: "Ask \(agent.agent.displayName) to find the folder")
        }
    }

    /// Where it is, then what's happening in it or what you last asked there.
    private var detail: String {
        switch item {
        case .session(let idea, let project):
            let session = library.sessions[idea.id]
            let now = session?.status == .needsYou || session?.status == .failed ? session?.note : nil
            return [project.name, now ?? search.request(of: idea)].compactMap(\.self).joined(separator: " · ")
        case .closed(let closed, let project):
            return [project.name, search.request(of: closed.idea)].compactMap(\.self).joined(separator: " · ")
        case .conversation(let conversation):
            let place = conversation.isRunningElsewhere
                ? String(localized: "Open in another terminal") : conversation.folder.abbreviatedPath
            return [place, search.request(of: conversation)].filter { !$0.isEmpty }.joined(separator: " · ")
        case .project(let project): return project.path.abbreviatedPath
        case .folder(let folder): return folder.path.abbreviatedPath
        case .ask: return String(localized: "“\(search.query)”")
        }
    }

    private var time: String? {
        switch item {
        case .session(let idea, _): idea.lastUsed.ago
        case .closed(let closed, _): closed.closedAt.ago
        case .conversation(let conversation): conversation.lastUsed.ago
        case .project(let project):
            project.ideas.isEmpty ? nil : String(localized: "\(project.ideas.count) open")
        case .folder, .ask: nil
        }
    }
}

extension Date {
    /// "Now", "4 min ago", "yesterday".
    var ago: String {
        -timeIntervalSinceNow < 60
            ? String(localized: "Now") : formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

extension String {
    /// "~/Documents/GitHub/app" for a folder in the home folder, and a name for the home folder itself.
    fileprivate var abbreviatedPath: String {
        let short = (self as NSString).abbreviatingWithTildeInPath
        return short == "~" ? String(localized: "Home folder") : short
    }
}

/// An AppKit text field, because SwiftUI can't give the keyboard to a field in the toolbar: on 24 Dec,
/// what was typed after ⌘K went into the selected session's terminal instead.
private struct KeyboardField: NSViewRepresentable {
    enum Key {
        /// It got the keyboard, or something else did.
        case focus, leave
        case type, submit, escape, up, down, tab
    }

    @Binding var text: String
    let isActive: Bool
    let onKey: (Key) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .preferredFont(forTextStyle: .body)
        field.placeholderString = String(localized: "Search sessions")
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.onFocus = { [weak coordinator = context.coordinator] in coordinator?.parent.onKey(.focus) }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        guard isActive != field.wasActive else { return }
        field.wasActive = isActive
        // After this update, so nothing here changes the state SwiftUI is reading.
        Task { @MainActor [weak field] in
            guard let field, let window = field.window, field.wasActive == isActive else { return }
            if isActive, field.currentEditor() == nil {
                window.makeFirstResponder(field)
            } else if !isActive, field.currentEditor() != nil {
                window.makeFirstResponder(nil)
            }
        }
    }

    final class Field: NSTextField {
        var onFocus: () -> Void = {}
        var wasActive = false

        /// Only a click or ⌘K. A window that opens gives the keyboard to the first field it finds, which
        /// opened search by itself.
        override var acceptsFirstResponder: Bool {
            wasActive || [.leftMouseDown, .leftMouseUp].contains(NSApp.currentEvent?.type)
        }

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            if became { onFocus() }
            return became
        }
    }

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: KeyboardField

        init(_ parent: KeyboardField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.onKey(.type)
            parent.text = field.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) { parent.onKey(.leave) }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let key: Key? =
                switch selector {
                case #selector(NSResponder.insertNewline(_:)): .submit
                case #selector(NSResponder.cancelOperation(_:)): .escape
                case #selector(NSResponder.moveUp(_:)): .up
                case #selector(NSResponder.moveDown(_:)): .down
                case #selector(NSResponder.insertTab(_:)): .tab
                default: nil
                }
            guard let key else { return false }
            parent.onKey(key)
            return true
        }
    }
}
