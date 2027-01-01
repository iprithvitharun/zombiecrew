import Foundation
import Testing

@testable import HarmonicCore

@Suite("Jobs (D62)")
struct JobsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: text)!
    }

    @Test("A weekly job's next time is the first one after now, over the weekend too")
    func next() {
        let asks = JobSchedule.weekly(days: JobSchedule.weekdays, times: [600, 840, 1080])
        // 28 December 2026 is a Monday.
        #expect(asks.next(after: date("2026-12-28 09:59"), calendar: calendar) == date("2026-12-28 10:00"))
        #expect(asks.next(after: date("2026-12-28 10:00"), calendar: calendar) == date("2026-12-28 14:00"), "not the same time again")
        #expect(asks.next(after: date("2026-12-28 18:01"), calendar: calendar) == date("2026-12-29 10:00"))
        #expect(asks.next(after: date("2027-01-01 18:30"), calendar: calendar) == date("2027-01-04 10:00"), "Friday to Monday, over New Year")
        #expect(JobSchedule.weekly(days: [], times: [600]).next(after: .now) == nil)
        let once = JobSchedule.once(date("2026-12-28 18:00"))
        #expect(once.next(after: date("2026-12-28 17:00")) == date("2026-12-28 18:00"))
        #expect(once.next(after: date("2026-12-28 18:00")) == nil)
    }

    @Test("When the clocks change, a time that's skipped comes an hour later, and none comes twice", arguments: [
        "Europe/London", "America/Los_Angeles",
    ])
    func clockChange(zone: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        for time in [60, 90, 120, 150] {
            let nightly = JobSchedule.weekly(days: JobSchedule.everyDay, times: [time])
            var at = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
            for day in 1...365 {
                at = nightly.next(after: at, calendar: calendar)!
                #expect(calendar.dayOfYear(of: at) == day, "\(time / 60):\(time % 60) on \(at)")
            }
        }
    }

    @Test("A schedule reads as you'd say it")
    func words() {
        func words(_ schedule: JobSchedule) -> String {
            schedule.words(
                calendar: calendar,
                time: { let parts = calendar.dateComponents([.hour, .minute], from: $0); return String(format: "%02d:%02d", parts.hour!, parts.minute!) },
                day: { "day \(calendar.component(.day, from: $0))" })
        }
        #expect(words(.weekly(days: JobSchedule.weekdays, times: [600, 840, 1080])) == "weekdays at 10:00, 14:00 and 18:00")
        #expect(words(.weekly(days: JobSchedule.everyDay, times: [545])) == "every day at 09:05")
        #expect(words(.weekly(days: [1, 2, 6], times: [0, 1439])) == "Mon, Fri and Sun at 00:00 and 23:59")
        #expect(words(.once(date("2026-12-31 18:30"))) == "once, day 31 at 18:30")
        // Many times, evenly spread, are read as one.
        func every(_ step: Int, from first: Int, to last: Int) -> [Int] { Array(stride(from: first, through: last, by: step)) }
        #expect(words(.weekly(days: JobSchedule.weekdays, times: every(60, from: 600, to: 1320))) == "weekdays, every hour from 10:00 to 22:00")
        #expect(words(.weekly(days: JobSchedule.everyDay, times: every(120, from: 480, to: 1200))) == "every day, every 2 hours from 08:00 to 20:00")
        #expect(words(.weekly(days: [2], times: every(30, from: 540, to: 660))) == "Mon, every half hour from 09:00 to 11:00")
        #expect(words(.weekly(days: [2], times: every(45, from: 540, to: 720))) == "Mon, every 45 minutes from 09:00 to 12:00")
        #expect(words(.weekly(days: JobSchedule.everyDay, times: every(60, from: 0, to: 1380))) == "every day, every hour", "it has no first and last")
        #expect(words(.weekly(days: [2], times: [540, 600, 660, 1080])) == "Mon at 09:00, 10:00, 11:00 and 18:00")
    }

    @Test("An hourly job runs on each hour, and next morning after the last")
    func hourly() {
        let hourly = JobSchedule.weekly(days: JobSchedule.weekdays, times: Array(stride(from: 600, through: 1320, by: 60)))
        #expect(hourly.next(after: date("2026-12-29 10:00"), calendar: calendar) == date("2026-12-29 11:00"))
        #expect(hourly.next(after: date("2026-12-29 14:59"), calendar: calendar) == date("2026-12-29 15:00"))
        #expect(hourly.next(after: date("2026-12-29 22:00"), calendar: calendar) == date("2026-12-30 10:00"))
    }

    @Test("A job's rounds each have their own report, and it's full when three wait")
    func rounds() {
        var job = Job(name: "Team asks", task: "x")
        #expect(job.reports.isEmpty && !job.isFull)
        for number in 1...4 {
            var round = Job.Round(id: UUID())
            #expect(round.isLooking && !round.isAnswered)
            (round.report, round.reportedAt) = ("Report \(number)", .now)
            #expect(!round.isLooking && !round.isAnswered)
            job.rounds.append(round)
        }
        #expect(job.reports == ["Report 1", "Report 2", "Report 3", "Report 4"] && job.isFull)
        // Answered, it no longer waits.
        for index in 0..<2 { job.rounds[index].report = nil }
        #expect(job.rounds[0].isAnswered && !job.rounds[0].isLooking && job.reports.count == 2 && !job.isFull)
        job.rounds[0].forgetReport()
        #expect(!job.rounds[0].isAnswered)
    }

    @Test("With three waiting, one they've seen and left on two visits makes way, so the job goes on")
    func makesWay() {
        let start = date("2026-12-31 09:00")
        func hours(_ count: Double) -> Date { start.addingTimeInterval(count * 3600) }
        var job = Job(name: "Team asks", task: "x")
        for number in 1...3 {
            var round = Job.Round(id: UUID())
            round.bring("Report \(number)", isSeen: number < 3, at: start)
            job.rounds.append(round)
        }
        #expect(job.isFull && job.skipped == nil)
        // Back and forth about it is one visit.
        for minutes in [10.0, 20, 70, 80, 90] { job.rounds[1].leave(at: hours(minutes / 60)) }
        #expect(job.rounds[1].timesLeft == 1 && job.isFull)
        job.rounds[1].leave(at: hours(4))
        #expect(job.skipped(at: hours(4.1)) == nil, "they may be about to answer it")
        #expect(job.skipped(at: hours(4.2))?.report == "Report 2")
        // One they can't have seen isn't left, however often they come back.
        for hour in 5...9 { job.rounds[2].leave(at: hours(Double(hour))) }
        #expect(job.rounds[2].timesLeft == nil)
        // With room for more, nothing has to go.
        job.rounds.removeFirst()
        #expect(job.skipped(at: hours(9)) == nil && !job.isFull)
        // What's new starts over.
        job.rounds[0].bring("Again", isSeen: true, at: hours(10))
        #expect(job.rounds[0].timesLeft == nil && job.rounds[0].leftAt == nil)
    }

    @Test("What a job may do without asking is added and taken back, and saved with it (D67)")
    func permissions() throws {
        var job = Job(name: "Team asks", task: "x")
        job.allow(.drafts(on: "app.slack.com"))
        job.allow(.drafts(on: "mail.example.com"))
        job.allow(.drafts(on: "app.slack.com"))
        job.allow(.pullRequests)
        #expect(job.draftsOn == ["app.slack.com", "mail.example.com"] && job.updatesPulls == true)
        #expect(try JSONDecoder().decode(Job.self, from: JSONEncoder().encode(job)) == job)
        job.askFirst(aboutDrafts: true, aboutPulls: false)
        #expect(job.draftsOn == nil && job.updatesPulls == true)
        job.askFirst(aboutDrafts: false, aboutPulls: true)
        #expect(job.updatesPulls == nil)
    }

    @Test("A website is one website", arguments: [
        ("app.slack.com", "app.slack.com"), ("https://App.Slack.com/client/T1/C1", "app.slack.com"), ("com", nil), ("*.slack.com", nil), ("slack com", nil), ("", nil),
        ("localhost", nil), ("a.com'); alert(1); ('", nil), ("user@mail.example.com", nil), ("-a.com", nil),
    ])
    func website(_ given: String, _ wanted: String?) { #expect(Job.website(from: given) == wanted) }

    @Test("A job's name is always one folder", arguments: [
        ("Team asks", "Team asks"), ("X / LinkedIn", "X - LinkedIn"), ("../../etc", "etc"), (".hidden", "hidden"), ("a:b\\c\n", "a-b-c-"),
    ])
    func name(_ given: String, _ wanted: String) { #expect(Job.name(from: given) == wanted) }

    @Test("A job is found by its name, however it's written")
    func called() {
        let job = Job(name: "Site check", task: "x")
        #expect(job.isCalled("Site check") && job.isCalled("site-check") && job.isCalled("SITE CHECK") && !job.isCalled("Site") && !job.isCalled("-"))
        #expect(Job(name: "✉️", task: "x").isCalled("✉️"))
    }

    @Test("Names with nothing in them aren't names")
    func noName() {
        for text in ["", "  ", "/", "..", "\n"] { #expect(Job.name(from: text) == nil, "\(text)") }
    }

    @Test("Jobs and directions are saved, and a library from before them still opens")
    func saved() throws {
        var job = Job(name: "Team asks", task: "Read the channel", schedule: .weekly(days: [2], times: [600]), nextRun: Date(timeIntervalSince1970: 1000))
        var round = Job.Round(id: UUID(), isAskedFor: true)
        round.report = "1. A reply"
        job.rounds = [round]
        let file = LibraryFile(directions: "Every morning", jobs: [job])
        let back = try LibraryFile.decode(try file.encoded())
        #expect(back.directions == "Every morning" && back.jobs.first?.schedule == job.schedule && back.jobs.first?.rounds == [round])
        let old = try LibraryFile.decode(Data(#"{"schemaVersion":1,"projects":[]}"#.utf8))
        #expect(old.jobs.isEmpty && old.directions.isEmpty && old.closed.isEmpty)
    }
}

private extension Calendar {
    func dayOfYear(of date: Date) -> Int { ordinality(of: .day, in: .year, for: date)! }
}
