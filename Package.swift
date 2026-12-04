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
        .executable(name: "PocketDockVerify", targets: ["PocketDockVerify"])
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
        )
    ]
)
