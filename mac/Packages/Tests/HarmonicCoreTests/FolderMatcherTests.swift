import Foundation
import Testing

@testable import HarmonicCore

@Suite("Finding a folder from what was said")
struct FolderMatcherTests {
    private let folders = [
        "/u/GitHub/AB-garden-proto", "/u/GitHub/meal-planner", "/u/GitHub/meal-planner-v2", "/u/GitHub/orchestrator",
        "/u/Documents/trip_video",
    ].map { URL(filePath: $0) }

    @Test("Spoken words find a hyphenated folder")
    func spoken() {
        #expect(
            FolderMatcher.folder(for: "Open AB-garden proto repository", among: folders)?.lastPathComponent
                == "AB-garden-proto")
        #expect(
            FolderMatcher.folder(for: "open a b garden proto", among: folders)?.lastPathComponent
                == "AB-garden-proto")
        #expect(
            FolderMatcher.folder(for: "Open the trip video folder", among: folders)?.lastPathComponent
                == "trip_video")
    }

    @Test("An exact name wins over a longer one that contains it")
    func exactWins() {
        #expect(FolderMatcher.folder(for: "open meal planner", among: folders)?.lastPathComponent == "meal-planner")
    }

    @Test("Part of one folder's name is enough; part of several is not")
    func partial() {
        #expect(
            FolderMatcher.folder(for: "open garden proto", among: folders)?.lastPathComponent
                == "AB-garden-proto")
        #expect(FolderMatcher.folder(for: "open meal", among: folders) == nil)
    }

    @Test("Vague requests are left for the agent")
    func vague() {
        #expect(FolderMatcher.folder(for: "open the repo I used for the lamp post", among: folders) == nil)
        #expect(FolderMatcher.folder(for: "open it", among: folders) == nil)
    }

    @Test("Filler words go")
    func filler() {
        #expect(FolderMatcher.spokenName(in: "Can you open the Meal-Planner repo please") == "meal planner")
    }

    @Test("Search lists every folder a name could mean, the exact one first")
    func matches() {
        let names = FolderMatcher.matches(for: "open the meal planner", among: folders).map(\.lastPathComponent)
        #expect(names.first == "meal-planner")
        #expect(names.count > 1)
        #expect(FolderMatcher.matches(for: "me", among: folders).isEmpty)
        #expect(FolderMatcher.matches(for: "meal", among: folders, limit: 1).count == 1)
    }

    @Test("Folders macOS guards are read only when a project already lives in them")
    func guardedFolders() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "crew-home-\(UUID().uuidString)")
        for path in ["Developer/tools", "Documents/notes", "Documents/GitHub/shop", "Documents/GitHub/blog", "Desktop/art"] {
            try FileManager.default.createDirectory(at: home.appending(path: path), withIntermediateDirectories: true)
        }
        func names(_ projects: [String]) -> Set<String> {
            Set(FolderMatcher.candidates(home: home, projectPaths: projects.map { home.appending(path: $0).path })
                .map(\.lastPathComponent))
        }
        #expect(names([]) == ["tools"])
        #expect(names(["Developer/tools"]) == ["tools"])
        #expect(names(["Documents/GitHub/shop"]) == ["tools", "notes", "shop", "blog"])
        #expect(names(["Desktop/art"]) == ["tools", "art"])
    }
}
