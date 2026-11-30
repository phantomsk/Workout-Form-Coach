// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FormCoachKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "Analysis", targets: ["Analysis"]),
        .library(name: "Capture", targets: ["Capture"]),
    ],
    targets: [
        // Pure Swift, Foundation only. Builds and tests on macOS.
        .target(name: "Analysis"),
        // AVFoundation + Vision. iOS-only code is wrapped in `#if os(iOS)` so the
        // whole package still builds for `swift test` on macOS.
        .target(name: "Capture", dependencies: ["Analysis"]),
        .testTarget(
            name: "AnalysisTests",
            dependencies: ["Analysis"],
            resources: [.copy("Fixtures/squat_side_fixture.json")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
