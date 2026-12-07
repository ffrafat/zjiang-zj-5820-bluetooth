// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ZJLabel",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ZJLabel",
            path: "Sources/ZJLabel",
            linkerSettings: [
                .linkedFramework("IOBluetooth"), .linkedFramework("CoreBluetooth"),
                // Runs on macOS 13+, but record the current SDK (26+) in the binary. SwiftPM otherwise
                // records SDK 13, and macOS then shows the old design instead of Liquid Glass.
                .unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                              "-Xlinker", "13.0", "-Xlinker", "26.0"])
            ]
        )
    ]
)
