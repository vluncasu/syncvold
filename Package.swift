// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "syncvold",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "syncvold-cli", targets: ["syncvold-cli"]),
        .executable(name: "SyncVold", targets: ["SyncVold"]),
    ],
    targets: [
        .executableTarget(
            name: "syncvold-cli",
            path: "Sources/CLI",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Cocoa"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .executableTarget(
            name: "SyncVold",
            path: "Sources/GUI",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Cocoa"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
