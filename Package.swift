// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Turnstile",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic, no AppKit, so it can be unit tested without hardware.
        .target(name: "TurnstileCore"),
        .executableTarget(name: "Turnstile", dependencies: ["TurnstileCore"]),
        .testTarget(name: "TurnstileTests", dependencies: ["TurnstileCore", "Turnstile"]),
    ],
    swiftLanguageModes: [.v5]
)
