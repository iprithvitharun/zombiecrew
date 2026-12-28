import Foundation

/// When a job runs (D62).
public enum JobSchedule: Codable, Hashable, Sendable {
    /// Every week on these `Calendar` weekdays (1 is Sunday), at these minutes after midnight.
    case weekly(days: [Int], times: [Int])
    case once(Date)

    public static let everyDay = Array(1...7)
    public static let weekdays = [2, 3, 4, 5, 6]
    public static let weekends = [1, 7]

    /// The first time after `date`, or nil when there isn't one.
    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .once(let time): return time > date ? time : nil
        case .weekly(let days, let times):
            return days.flatMap { day in
                times.compactMap { time in
                    calendar.nextDate(
                        after: date, matching: DateComponents(hour: time / 60, minute: time % 60, weekday: day),
                        matchingPolicy: .nextTime)
                }
            }.min()
        }
    }

    /// "weekdays at 10:00, 14:00 and 18:00", with each time as `time` writes it.
    public func words(calendar: Calendar = .current, time: (Date) -> String, day: (Date) -> String) -> String {
        switch self {
        case .once(let date): return "once, \(day(date)) at \(time(date))"
        case .weekly(let days, let times):
            let midnight = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
            let clock = times.compactMap { calendar.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: midnight) }
            let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            let which =
                switch days {
                case Self.everyDay: "every day"
                case Self.weekdays: "weekdays"
                case Self.weekends: "weekends"
                // The week starts on Monday here, whatever the numbers say.
                default: Self.list(days.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.map { names[$0 - 1] })
                }
            return "\(which) at \(Self.list(clock.map(time)))"
        }
    }

    private static func list(_ items: [String]) -> String {
        guard let last = items.last, items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// Something the front desk has done for the user again and again (D62). Each time is a round: a new
/// session that reads the job's notes, does the job and saves its notes.
public struct Job: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// What it's called, and the name of its folder of notes.
    public var name: String
    /// What a round does, beyond what the user's directions say.
    public var task: String
    /// Nil: only when the user asks.
    public var schedule: JobSchedule?
    public var nextRun: Date?
    /// When the last round began.
    public var lastRun: Date?
    public var isPaused: Bool?
    /// At its time the front desk says its task to the user. There's no round.
    public var isReminder: Bool?
    /// Made from the user's directions, so a change to those can change it or take it away.
    public var isFromDirections: Bool?
    /// The session of the round that's going on, or that waits for the user.
    public var round: UUID?
    /// What that round has for the user, until they've answered.
    public var report: String?
    /// When that came. It's kept while the round does what they answered.
    public var reportedAt: Date?
    /// When they could first have read it. What they said before that is no answer to it.
    public var shownAt: Date?
    /// The user asked for that round, so they hear how it went, also when it found nothing.
    public var isAskedFor: Bool?
    /// The user stopped that round, so the app doesn't start it again by itself.
    public var wasStopped: Bool?
    /// How the last round ended, in its own words.
    public var result: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(), name: String, task: String, schedule: JobSchedule? = nil, nextRun: Date? = nil,
        isReminder: Bool = false, createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.task = task
        self.schedule = schedule
        self.nextRun = nextRun
        self.isReminder = isReminder ? true : nil
        self.createdAt = createdAt
    }

    /// Its round is doing what the user said to its report.
    public var isAnswered: Bool { reportedAt != nil && report == nil }

    /// Nothing waits for the user any more.
    public mutating func forgetReport() { (report, reportedAt, shownAt) = (nil, nil, nil) }

    public static let longestName = 40

    /// Whether this is what's meant by `name`: "site-check" is "Site check".
    public func isCalled(_ name: String) -> Bool {
        func plain(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }
        return self.name == name || (!plain(name).isEmpty && plain(self.name) == plain(name))
    }

    /// A name that can be a folder's too, or nil when nothing is left of it.
    public static func name(from text: String) -> String? {
        let cleaned = text.replacing(/[\/:\\\p{Cc}]+/, with: "-").trimmingCharacters(in: .whitespaces)
            .drop { $0 == "." || $0 == "-" }.prefix(longestName).trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? nil : cleaned
    }
}
