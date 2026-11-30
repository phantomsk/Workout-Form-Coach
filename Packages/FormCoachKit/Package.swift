// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FormCoachKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "Analysis", targets: ["Analysis"]),
        .library(name: "Capture", targets: ["Capture"]),
        .library(name: "DemoContent", targets: ["DemoContent"]),
    ],
    targets: [
        // Pure Swift, Foundation only. Builds and tests on macOS.
        .target(name: "Analysis"),
        // AVFoundation + Vision. iOS-only code is wrapped in `#if os(iOS)` so the
        // whole package still builds for `swift test` on macOS.
        .target(name: "Capture", dependencies: ["Analysis"]),
        // Synthetic keypoint recordings used by the app's replay mode and the tests.
        .target(
            name: "DemoContent",
            dependencies: ["Analysis"],
            resources: [.copy("Resources/squat_side_fixture.json")]
        ),
        .testTarget(
            name: "AnalysisTests",
            dependencies: ["Analysis", "DemoContent"],
            // Real recorded sets with hand counts, used as golden rep-count tests.
            resources: [.copy("Fixtures/recorded")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
