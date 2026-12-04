// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Parcel",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ParcelCore", targets: ["ParcelCore"]),
        .executable(name: "ParcelApp", targets: ["ParcelApp"]),
        .executable(name: "ParcelVerify", targets: ["ParcelVerify"])
    ],
    targets: [
        .target(
            name: "ParcelCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "ParcelApp",
            dependencies: ["ParcelCore"]
        ),
        .executableTarget(
            name: "ParcelVerify",
            dependencies: ["ParcelCore"]
        )
    ]
)
