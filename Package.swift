// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PocketDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PocketDockCore", targets: ["PocketDockCore"]),
        .executable(name: "PocketDockApp", targets: ["PocketDockApp"]),
        .executable(name: "PocketDockVerify", targets: ["PocketDockVerify"]),
        .executable(name: "PocketDockWidgets", targets: ["PocketDockWidgets"])
    ],
    targets: [
        .target(
            name: "PocketDockCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("EventKit"),
                .linkedFramework("Contacts")
            ]
        ),
        .executableTarget(
            name: "PocketDockApp",
            dependencies: ["PocketDockCore"]
        ),
        .executableTarget(
            name: "PocketDockVerify",
            dependencies: ["PocketDockCore"]
        ),
        .executableTarget(
            name: "PocketDockWidgets",
            dependencies: ["PocketDockCore"],
            swiftSettings: [
                .unsafeFlags(["-application-extension"])
            ],
            linkerSettings: [
                .linkedFramework("WidgetKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppIntents"),
                .unsafeFlags(["-Xlinker", "-application_extension"])
            ]
        )
    ]
)
