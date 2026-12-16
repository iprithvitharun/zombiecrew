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
}
