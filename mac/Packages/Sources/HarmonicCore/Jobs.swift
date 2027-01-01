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

    /// "weekdays at 10:00, 14:00 and 18:00", or "weekdays, every hour from 09:00 to 18:00", with each time as `time` writes it.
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
            guard let step = Self.step(between: times), let first = clock.first, let last = clock.last else {
                return "\(which) at \(Self.list(clock.map(time)))"
            }
            let every =
                switch step {
                case 1: "minute"
                case 30: "half hour"
                case 60: "hour"
                default: step % 60 == 0 ? "\(step / 60) hours" : "\(step) minutes"
                }
            // Round the clock, it has no first and last.
            return "\(which), every \(every)" + (times.count * step == 24 * 60 ? "" : " from \(time(first)) to \(time(last))")
        }
    }

    /// The minutes between times that are evenly spread. Up to three are easier to read one by one.
    private static func step(between times: [Int]) -> Int? {
        let steps = Set(zip(times, times.dropFirst()).map { $1 - $0 })
        return times.count > 3 && steps.count == 1 ? steps.first : nil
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
    /// When the last round began that got to its end, so the next one goes on from there.
    public var lastRun: Date?
    public var isPaused: Bool?
    /// At its time the front desk says its task to the user. There's no round.
    public var isReminder: Bool?
    /// Made from the user's directions, so a change to those can change it or take it away.
    public var isFromDirections: Bool?
    /// Websites where it may leave a message typed and unsent without asking, such as "app.slack.com" (D67).
    public var draftsOn: [String]?
    /// It may push to the user's own open pull requests, and answer review bots there, without asking (D67).
    public var updatesPulls: Bool?
    /// Those that aren't over, oldest first: one can be looking while others wait for the user or do what they answered.
    public var rounds: [Round] = []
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

    /// What waits for the user, oldest first.
    public var reports: [String] { rounds.compactMap(\.report) }
    /// With this many reports unanswered, the job looks no further by itself, unless one of them makes way.
    public static let mostReports = 3
    public var isFull: Bool { reports.count >= Self.mostReports && skipped == nil }
    /// With that many, the oldest one makes way that the user has seen and left twice (D66).
    public var skipped: Round? { skipped(at: .now) }
    public func skipped(at now: Date) -> Round? {
        guard reports.count >= Self.mostReports else { return nil }
        // Not while they're still at the front desk: they may be about to answer it.
        return rounds.first { $0.report != nil && $0.timesLeft ?? 0 >= 2 && now.timeIntervalSince($0.leftAt ?? now) > 600 }
    }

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

extension Job {
    /// One time a job runs, in a session of its own.
    public struct Round: Codable, Hashable, Identifiable, Sendable {
        /// Its session.
        public let id: UUID
        /// What it has for the user, until they've answered.
        public var report: String?
        /// When that came. It's kept while the round does what they answered.
        public var reportedAt: Date?
        /// When they could first have read it. What they said before that is no answer to it.
        public var shownAt: Date?
        /// How often they've come back to the front desk since they could read it, and left it, and when last.
        public private(set) var timesLeft: Int?
        public private(set) var leftAt: Date?
        /// The user asked for it, so they hear how it went, also when it found nothing.
        public var isAskedFor: Bool?
        /// The user stopped it, so the app doesn't start it again by itself.
        public var wasStopped: Bool?

        public init(id: UUID, isAskedFor: Bool = false) {
            self.id = id
            self.isAskedFor = isAskedFor ? true : nil
        }

        /// It has brought nothing yet.
        public var isLooking: Bool { reportedAt == nil }
        /// It's doing what the user said to its report.
        public var isAnswered: Bool { reportedAt != nil && report == nil }

        /// Nothing waits for the user any more.
        public mutating func forgetReport() { (report, reportedAt, shownAt, timesLeft, leftAt) = (nil, nil, nil, nil, nil) }

        /// They're at the front desk again. Going back and forth about it is one visit, so it counts once an hour.
        public mutating func leave(at now: Date = .now) {
            guard report != nil, let last = leftAt ?? shownAt, now.timeIntervalSince(last) > 3600 else { return }
            (timesLeft, leftAt) = ((timesLeft ?? 0) + 1, now)
        }

        /// A new report, which they've seen already if they have its session in front of them.
        public mutating func bring(_ text: String, isSeen: Bool, at now: Date = .now) {
            forgetReport()
            (report, reportedAt, shownAt) = (text, now, isSeen ? now : nil)
        }
    }
}

extension Job {
    /// What the user lets a job do without asking each time (D67). Everything else waits for a yes.
    public enum Permission: Equatable, Sendable {
        /// Leave a message typed and unsent on this website.
        case drafts(on: String)
        /// Push to their own open pull requests, and answer review bots there.
        case pullRequests
    }

    public mutating func allow(_ permission: Permission) {
        switch permission {
        case .drafts(let site): draftsOn = ((draftsOn ?? []).filter { $0 != site } + [site]).sorted()
        case .pullRequests: updatesPulls = true
        }
    }

    /// Asks first again, about drafts anywhere or about pull requests.
    public mutating func askFirst(aboutDrafts: Bool, aboutPulls: Bool) {
        if aboutDrafts { draftsOn = nil }
        if aboutPulls { updatesPulls = nil }
    }

    /// "app.slack.com" from what's written for a website, or nil when it isn't one. It's that one only, not
    /// the others whose names end the same.
    public static func website(from text: String) -> String? {
        let site = text.lowercased().trimmingCharacters(in: .whitespaces).replacing(/^https?:\/\//, with: "").prefix { !"/?#".contains($0) }
        return site.wholeMatch(of: /([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}/) == nil ? nil : String(site)
    }
}
