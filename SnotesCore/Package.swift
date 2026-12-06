// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnotesCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "SnotesCore", targets: ["SnotesCore"]),
    ],
    targets: [
        // Nick Lockwood's Expression 0.13.9 (MIT), unchanged: see its LICENSE.
        .target(name: "Expression", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "SnotesCore", dependencies: ["Expression"]),
        .testTarget(name: "SnotesCoreTests", dependencies: ["SnotesCore"]),
    ]
)
