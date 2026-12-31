// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Ting",
    platforms: [
        .macOS(.v14),
    ],
    dependencies: [
        // The shared kit. Package.resolved holds its one revision, also for Scripts/release: Scripts/check.sh moves it.
        .package(url: "https://github.com/bobuk-io/BobukKit.git", branch: "main"),
        // Automatic updates from the public GitHub release feed.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        // Pure logic: config, key names, leader state machine, binding tree. No AppKit.
        .target(
            name: "TingCore",
            dependencies: [.product(name: "BobukCore", package: "BobukKit")],
            path: "Sources/TingCore",
            swiftSettings: [.swiftLanguageMode(.v5)]),
        // Widga file models and validation are shared by Ting, its resident and offline tools.
        .target(name: "TingWidga", dependencies: ["TingCore"], path: "Sources/TingWidga",
                swiftSettings: [.swiftLanguageMode(.v5)]),
        // The SwiftUI look of a block, shared by the resident and Ting's panels.
        .target(name: "TingWidgaUI", dependencies: ["TingCore", "TingWidga"], path: "Sources/TingWidgaUI",
                swiftSettings: [.swiftLanguageMode(.v5)]),
        // Shared execution engine for the app and the console tool.
        .target(name: "TingRuntime", dependencies: ["TingCore", .product(name: "BobukCore", package: "BobukKit")],
                swiftSettings: [.swiftLanguageMode(.v5)]),
        // QuickJS-NG, unchanged, behind a small C interface (VENDORED.md). Only ting-micro links it, so Ting
        // itself has no JavaScript engine. The first two settings are those of its own build.
        .target(name: "CQuickJS", path: "Sources/CQuickJS", exclude: ["VENDORED.md", "upstream/LICENSE"],
                cSettings: [.define("_GNU_SOURCE"), .unsafeFlags(["-funsigned-char"]),
                            // The engine narrows sizes on purpose in some 300 places; its own build does not ask.
                            .disableWarning("shorten-64-to-32")]),
        // The process of one JavaScript micro-app: `ting-micro js-host`.
        .target(name: "TingJavaScript", dependencies: ["CQuickJS", "TingCore", "TingRuntime"], path: "Sources/TingJavaScript",
                swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "ting-micro", dependencies: ["TingRuntime", "TingJavaScript"], path: "Sources/TingMicroCLI",
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        // Widget validation and the supervised Widga resident.
        .executableTarget(name: "ting-widgets", dependencies: [
            "TingCore", "TingRuntime", "TingWidga", "TingWidgaUI", .product(name: "BobukUI", package: "BobukKit"),
            .product(name: "BobukSystem", package: "BobukKit")], path: "Sources/TingWidgets",
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "TingWidgetsTests", dependencies: ["ting-widgets", "TingCore", "TingWidga", "TingRuntime"],
                    swiftSettings: [.swiftLanguageMode(.v5)]),
        // The menu-bar app (AppKit + SwiftUI + Carbon).
        .executableTarget(
            name: "Ting",
            dependencies: ["TingCore", "TingRuntime", "TingWidga", "TingWidgaUI", .product(name: "Sparkle", package: "Sparkle"),
                           .product(name: "BobukCore", package: "BobukKit"),
                           .product(name: "BobukSystem", package: "BobukKit"),
                           .product(name: "BobukUI", package: "BobukKit"),
                           .product(name: "BobukUpdates", package: "BobukKit")],
            path: "Sources/Ting",
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "TingServiceTests",
            // Tests start ting-micro next to the test bundle.
            dependencies: ["Ting", "ting-micro", "TingCore", "TingRuntime",
                           .product(name: "BobukSystem", package: "BobukKit"),
                           .product(name: "BobukUI", package: "BobukKit"),
                           .product(name: "BobukUpdates", package: "BobukKit"),
                           .product(name: "BobukTestSupport", package: "BobukKit")],
            path: "Tests/TingServiceTests",
            swiftSettings: [.swiftLanguageMode(.v5)],
            // Swift Build leaves Sparkle.framework next to the test bundle, outside its default rpath.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path/../../.."])]),
        .testTarget(
            name: "TingCoreTests",
            dependencies: ["TingCore"],
            path: "Tests/TingCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
