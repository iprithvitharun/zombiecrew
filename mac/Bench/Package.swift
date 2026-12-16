// swift-tools-version: 6.2
// Terminal engine benchmark for the D15 revisit: six terminals streaming at once, SwiftTerm vs Ghostty.
// `swift run -c release TerminalBench --engine ghostty --workload agents`
import PackageDescription

let package = Package(
    name: "TerminalBench",
    platforms: [.macOS(.v26)],
    dependencies: [.package(path: "../Packages")],
    targets: [
        .executableTarget(
            name: "TerminalBench",
            dependencies: [.product(name: "AgentKit", package: "Packages")],
            swiftSettings: [.defaultIsolation(MainActor.self)])
    ],
    swiftLanguageModes: [.v5]
)
