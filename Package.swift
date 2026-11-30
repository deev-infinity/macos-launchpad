// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Launchpad",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Launchpad", targets: ["Launchpad"])
    ],
    targets: [
        .executableTarget(
            name: "Launchpad",
            path: "Sources/Launchpad",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
