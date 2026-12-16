import Foundation

/// Demo data for previews and the Gallery. Matches the canvas screens; no real repo names.
public enum Samples {
    public static let mealPlanner = Project(
        name: "meal-planner", path: "/Users/demo/HarmonicDemo/meal-planner", kind: .website, hue: "blue",
        baseBranch: "main",
        ideas: [
            Idea(
                title: "Punchier hero", task: "Make the hero say what the app does in one line.", agent: .claude,
                slug: "punchier-hero", copyPath: "/tmp/punchier-hero", branch: "idea/punchier-hero"),
            Idea(
                title: "Pricing table", task: "Add a pricing table with three plans.", agent: .codex,
                slug: "pricing-table", copyPath: "/tmp/pricing-table", branch: "idea/pricing-table"),
            Idea(
                title: "Dark theme", task: "Try a dark theme.", agent: .claude, slug: "dark-theme",
                copyPath: "/tmp/dark-theme", branch: "idea/dark-theme"),
        ])

    public static let tripVideo = Project(
        name: "trip-video", path: "/Users/demo/HarmonicDemo/trip-video", kind: .video, hue: "indigo",
        ideas: [
            Idea(
                title: "Faster cut", task: "Cut the intro to 20 seconds.", agent: .claude, slug: "faster-cut",
                copyPath: "/tmp/faster-cut")
        ])

    public static let deskOrganizer = Project(
        name: "desk-organizer", path: "/Users/demo/HarmonicDemo/desk-organizer", kind: .model3D, hue: "teal")

    public static let projects = [mealPlanner, tripVideo, deskOrganizer]
}
