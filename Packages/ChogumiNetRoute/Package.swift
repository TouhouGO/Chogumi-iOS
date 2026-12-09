// swift-tools-version: 6.2
import Foundation
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let echXCFrameworkRelativePath = "Frameworks/ChogumiECHCore.xcframework"
let echXCFrameworkExists = FileManager.default.fileExists(
    atPath: packageDirectory.appendingPathComponent(echXCFrameworkRelativePath).path
)
let networkChannel = ProcessInfo.processInfo.environment["CHOGUMI_NETWORK_CHANNEL"] ?? "full"
precondition(["full", "proxy", "system"].contains(networkChannel), "CHOGUMI_NETWORK_CHANNEL must be full, proxy, or system")
let includeECHCoreBinary = echXCFrameworkExists && networkChannel == "full"
let channelSettings: [SwiftSetting] = switch networkChannel {
case "system": [.define("CHOGUMI_DISABLE_NETWORK_ROUTING")]
case "proxy": [.define("CHOGUMI_DISABLE_DIRECT_ECH")]
default: includeECHCoreBinary ? [] : [.define("CHOGUMI_DISABLE_DIRECT_ECH")]
}

var netRouteDependencies: [Target.Dependency] = [
    .product(name: "ChogumiModel", package: "ChogumiKit"),
    .product(name: "ChogumiNetwork", package: "ChogumiKit"),
]
var packageTargets: [Target] = []

if includeECHCoreBinary {
    packageTargets.append(
        .binaryTarget(
            name: "ChogumiECHCore",
            path: echXCFrameworkRelativePath
        )
    )
    netRouteDependencies.append("ChogumiECHCore")
}

packageTargets.append(
    .target(
        name: "ChogumiNetRoute",
        dependencies: netRouteDependencies,
        swiftSettings: strict + channelSettings,
        linkerSettings: [
            .linkedFramework("Security"),
            .linkedFramework("CoreFoundation"),
            .linkedLibrary("resolv"),
        ]
    )
)

packageTargets.append(
    .testTarget(
        name: "ChogumiNetRouteTests",
        dependencies: [
            "ChogumiNetRoute",
            .product(name: "ChogumiModel", package: "ChogumiKit"),
            .product(name: "ChogumiNetwork", package: "ChogumiKit"),
        ],
        swiftSettings: strict + channelSettings
    )
)

let package = Package(
    name: "ChogumiNetRoute",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "ChogumiNetRoute", targets: ["ChogumiNetRoute"]),
    ],
    dependencies: [
        .package(path: "../ChogumiKit"),
    ],
    targets: packageTargets
)
