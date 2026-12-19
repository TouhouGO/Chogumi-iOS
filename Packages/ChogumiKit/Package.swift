// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "ChogumiKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "ChogumiModel", targets: ["ChogumiModel"]),
        .library(name: "ChogumiNetwork", targets: ["ChogumiNetwork"]),
        .library(name: "ChogumiData", targets: ["ChogumiData"]),
        .library(name: "ChogumiUI", targets: ["ChogumiUI"]),
    ],
    targets: [
        .target(name: "ChogumiModel", swiftSettings: strict),
        .target(name: "ChogumiNetwork", dependencies: ["ChogumiModel"], swiftSettings: strict),
        .target(
            name: "ChogumiData",
            dependencies: ["ChogumiModel", "ChogumiNetwork"],
            swiftSettings: strict,
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(name: "ChogumiUI", dependencies: ["ChogumiModel"], swiftSettings: strict),
        .testTarget(name: "ChogumiModelTests", dependencies: ["ChogumiModel"], swiftSettings: strict),
        .testTarget(name: "ChogumiNetworkTests", dependencies: ["ChogumiModel", "ChogumiNetwork"], swiftSettings: strict),
        .testTarget(
            name: "ChogumiDataTests",
            dependencies: ["ChogumiModel", "ChogumiNetwork", "ChogumiData"],
            swiftSettings: strict
        ),
        .testTarget(name: "ChogumiUITests", dependencies: ["ChogumiModel", "ChogumiUI", "ChogumiData"], swiftSettings: strict),
    ]
)
