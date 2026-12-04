// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pocker",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PockerCore", targets: ["PockerCore"]),
        .executable(name: "PockerApp", targets: ["PockerApp"]),
        .executable(name: "PockerVerify", targets: ["PockerVerify"])
    ],
    targets: [
        .target(
            name: "PockerCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("EventKit"),
                .linkedFramework("Contacts")
            ]
        ),
        .executableTarget(
            name: "PockerApp",
            dependencies: ["PockerCore"]
        ),
        .executableTarget(
            name: "PockerVerify",
            dependencies: ["PockerCore"]
        )
    ]
)
