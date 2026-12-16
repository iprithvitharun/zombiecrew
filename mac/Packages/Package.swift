// swift-tools-version: 6.2
// One local package, five modules. Dependencies only point down (D13):
// App → ResultKit, AgentKit, Workspace → HarmonicCore; App → HarmonicDesign.
// HarmonicDesign imports nothing of ours, so the Gallery renders without app logic.
import PackageDescription

let package = Package(
    name: "HarmonicPackages",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "HarmonicDesign", targets: ["HarmonicDesign"]),
        .library(name: "HarmonicCore", targets: ["HarmonicCore"]),
        .library(name: "AgentKit", targets: ["AgentKit"]),
        .library(name: "Workspace", targets: ["Workspace"]),
        .library(name: "ResultKit", targets: ["ResultKit"]),
    ],
    dependencies: [
        // The PTY, and the emulator when TerminalEngine is swiftterm (D15).
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", exact: "1.99.6"),
        // Ghostty's engine, prebuilt, with a Swift view and 485 themes (D27). Our fork of
        // Lakr233/libghostty-spm: its release plus one setting, drawsOutputOnRendererThread.
        .package(url: "https://github.com/iprithvitharun/libghostty-spm.git", exact: "2.2.2026120701-harmonic.1"),
    ],
    targets: [
        .target(name: "HarmonicDesign"),
        .target(name: "HarmonicCore"),
        .target(
            name: "AgentKit",
            dependencies: [
                "HarmonicCore", "SwiftTerm",
                .product(name: "GhosttyTerminal", package: "libghostty-spm"),
                .product(name: "GhosttyTheme", package: "libghostty-spm"),
            ]),
        .target(name: "Workspace", dependencies: ["HarmonicCore"]),
        .target(name: "ResultKit", dependencies: ["HarmonicCore"]),
        .testTarget(name: "HarmonicDesignTests", dependencies: ["HarmonicDesign"]),
        .testTarget(name: "HarmonicCoreTests", dependencies: ["HarmonicCore"]),
        .testTarget(name: "ResultKitTests", dependencies: ["ResultKit"]),
        .testTarget(name: "AgentKitTests", dependencies: ["AgentKit"]),
        .testTarget(name: "WorkspaceTests", dependencies: ["Workspace"]),
    ],
    swiftLanguageModes: [.v6]
)
