// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "xcap",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "XCapCore", targets: ["XCapCore"]),
        .executable(name: "xcap", targets: ["xcap"]),
    ],
    targets: [
        .target(
            name: "XCapCore",
            path: "Sources/XCapCore"
        ),
        .executableTarget(
            name: "xcap",
            dependencies: ["XCapCore"],
            path: "Sources/xcap",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .testTarget(
            name: "XCapCoreTests",
            dependencies: ["XCapCore"],
            path: "Tests/XCapCoreTests"
        ),
    ]
)
