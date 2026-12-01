// swift-tools-version:5.9
// Only used to unit-test the storage logic with `swift test`.
// The app itself is built from project.yml (XcodeGen), which compiles the same files.
import PackageDescription

let package = Package(
    name: "ClipCore",
    targets: [
        .target(name: "ClipCore", path: "Sources/ClipCore"),
        .testTarget(name: "ClipCoreTests", dependencies: ["ClipCore"], path: "Tests/ClipCoreTests"),
    ]
)
