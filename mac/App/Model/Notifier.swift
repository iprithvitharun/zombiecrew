import AppKit
import UserNotifications

/// Tells you a session needs you while you're in another app (D53). A question in text can be answered
/// right in the notification. A permission can't: it opens the session, so nothing is allowed unread.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: (UUID) -> Void = { _ in }
    var onAnswer: (_ session: UUID, _ reply: String, _ question: String) -> Void = { _, _, _ in }

    private let center = UNUserNotificationCenter.current()
    /// The sessions with a notification showing, or about to.
    private var asking: Set<UUID> = []
    private var hasAsked = false
    private var observers: [any NSObjectProtocol] = []

    private nonisolated static let questionCategory = "question"
    private nonisolated static let answerAction = "answer"
    private nonisolated static let questionKey = "question"

    override init() {
        super.init()
        center.delegate = self
        let answer = UNTextInputNotificationAction(
            identifier: Self.answerAction, title: String(localized: "Answer"), options: [],
            textInputButtonTitle: String(localized: "Send"), textInputPlaceholder: String(localized: "Your answer"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.questionCategory, actions: [answer], intentIdentifiers: [])
        ])
        // In the app, the sidebar says what needs you. Once it quits, nothing can answer.
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.willTerminateNotification] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.withdrawAll() }
                })
        }
    }

    /// Lets macOS ask the user, once. Done while they're in the app and have just set an agent to work: in
    /// another app they'd miss the prompt, and an unanswered one counts as no.
    func askPermission() {
        guard !hasAsked else { return }
        hasAsked = true
        Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    var isAllowed: Bool {
        get async { await center.notificationSettings().authorizationStatus == .authorized }
    }

    /// `question` is set when the answer is a sentence, which can be typed in the notification.
    func show(_ session: UUID, title: String, project: String?, message: String, question: String?) {
        asking.insert(session)
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = project ?? ""
        content.body = message
        content.sound = .default
        content.threadIdentifier = session.uuidString
        if let question {
            content.categoryIdentifier = Self.questionCategory
            content.userInfo = [Self.questionKey: question]
        }
        let request = UNNotificationRequest(identifier: session.uuidString, content: content, trigger: nil)
        Task {
            let isAllowed = await isAllowed
            guard asking.contains(session) else { return }
            guard isAllowed else {
                NSApp.requestUserAttention(.informationalRequest)
                return
            }
            try? await center.add(request)
            // Answered while macOS was putting it up.
            if !asking.contains(session) { remove(session) }
        }
    }

    func withdraw(_ session: UUID) {
        if asking.remove(session) != nil { remove(session) }
    }

    private func remove(_ session: UUID) {
        center.removeDeliveredNotifications(withIdentifiers: [session.uuidString])
    }

    private func withdrawAll() {
        asking = []
        center.removeAllDeliveredNotifications()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        guard let session = UUID(uuidString: response.notification.request.identifier) else { return }
        let question = content.userInfo[Self.questionKey] as? String
        let reply = (response as? UNTextInputNotificationResponse)?.userText
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let action = response.actionIdentifier
        await MainActor.run {
            if let question, let reply, !reply.isEmpty {
                onAnswer(session, reply, question)
            } else if action == UNNotificationDefaultActionIdentifier {
                onOpen(session)
            }
        }
    }
}
