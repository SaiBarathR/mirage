// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Mirage",
    platforms: [.macOS(.v14)],
    targets: [
        // Thin Objective-C wrapper over CoreGraphics' private CGVirtualDisplay
        // classes. Every class is looked up at run time, so a macOS release that
        // drops them makes `MRVirtualDisplay.isAvailable` false instead of
        // failing to launch.
        .target(
            name: "CVirtualDisplay",
            path: "Sources/CVirtualDisplay",
            linkerSettings: [.linkedFramework("CoreGraphics")]
        ),
        // Models, presets, mode planning, persistence and the keep-awake policy.
        // No AppKit, so it is unit-testable.
        .target(
            name: "MirageCore",
            path: "Sources/MirageCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Mirage",
            dependencies: ["CVirtualDisplay", "MirageCore"],
            path: "Sources/Mirage",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "MirageCoreTests",
            dependencies: ["MirageCore"],
            path: "Tests/MirageCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
