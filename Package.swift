// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GLIDE",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "GLIDE", targets: ["GLIDE"]),
        .library(name: "GLIDECore", targets: ["GLIDECore"])
    ],
    targets: [
        .target(
            name: "GLIDECore",
            path: "Sources/GLIDE",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("EventKit"),
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "GLIDE",
            dependencies: ["GLIDECore"],
            path: "Sources/GLIDEApp",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "GLIDETests",
            dependencies: ["GLIDECore"],
            path: "Tests/GLIDETests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
