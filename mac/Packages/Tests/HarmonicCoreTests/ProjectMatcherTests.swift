import Foundation
import Testing

@testable import HarmonicCore

@Suite("Guessing a new session's project")
struct ProjectMatcherTests {
    private let meal = Project(name: "meal-planner", path: "/demo/meal-planner", kind: .website, hue: "blue")
    private let trip = Project(name: "trip-video", path: "/demo/trip-video", kind: .video, hue: "pink")
    private let tripCut = Project(name: "trip-video-cut", path: "/demo/trip-video-cut", kind: .video, hue: "teal")
    private let quick = Project(name: "Quick Sessions", path: "/hn/Quick Sessions", kind: .quick, hue: "indigo")
    private var all: [Project] { [meal, trip, tripCut, quick] }

    @Test("A project named in the text wins over the one in view")
    func named() {
        let found = ProjectMatcher.destination(for: "Trim the intro of trip video", in: all, preferred: meal)
        #expect(found?.id == trip.id)
    }

    @Test("Spelling of separators and case doesn't matter")
    func normalising() {
        for text in ["fix Meal Planner's header", "fix meal_planner header", "fix MEAL-PLANNER header"] {
            #expect(ProjectMatcher.named(in: text, projects: all, preferred: nil)?.id == meal.id)
        }
    }

    @Test("Only whole words count")
    func wholeWords() {
        #expect(ProjectMatcher.named(in: "a planner for meals", projects: all, preferred: nil) == nil)
        #expect(ProjectMatcher.named(in: "the trip-videos folder", projects: all, preferred: nil) == nil)
    }

    @Test("The longest name wins")
    func longest() {
        let found = ProjectMatcher.named(in: "export trip-video-cut again", projects: all, preferred: trip)
        #expect(found?.id == tripCut.id)
    }

    @Test("Nothing named: the project in view, else no project")
    func fallback() {
        #expect(ProjectMatcher.destination(for: "make it punchier", in: all, preferred: trip)?.id == trip.id)
        #expect(ProjectMatcher.destination(for: "make it punchier", in: all, preferred: nil) == nil)
    }

    @Test("Quick Sessions is never a guess")
    func neverQuick() {
        #expect(ProjectMatcher.named(in: "open quick sessions", projects: all, preferred: nil) == nil)
    }

    @Test("A one-word name counts only when the text points at it")
    func oneWord() {
        let web = Project(name: "web", path: "/demo/web", kind: .website, hue: "green")
        let projects = [meal, web]
        #expect(ProjectMatcher.destination(for: "make a web page", in: projects, preferred: meal)?.id == meal.id)
        for text in ["fix the header in web", "add dark mode to Web", "the web repo needs a readme"] {
            #expect(ProjectMatcher.named(in: text, projects: projects, preferred: meal)?.id == web.id)
        }
    }

    @Test("A folder name counts as well as the project's name")
    func folderName() {
        let renamed = Project(name: "Recipes site", path: "/demo/meal-planner", kind: .website, hue: "blue")
        #expect(ProjectMatcher.named(in: "deploy meal-planner", projects: [renamed], preferred: nil)?.id == renamed.id)
    }
}
