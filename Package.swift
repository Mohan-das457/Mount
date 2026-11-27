// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "iland",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ILandCore",
            targets: ["ILandCore"]
        ),
        .executable(
            name: "iland",
            targets: ["ILandApp"]
        )
    ],
    targets: [
        .target(
            name: "ILandCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("EventKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("Carbon"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "ILandApp",
            dependencies: ["ILandCore"]
        ),
        .testTarget(
            name: "ILandCoreTests",
            dependencies: ["ILandCore"]
        )
    ]
)
