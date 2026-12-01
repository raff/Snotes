// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SnotesCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "SnotesCore", targets: ["SnotesCore"]),
    ],
    targets: [
        .target(name: "SnotesCore"),
        .testTarget(name: "SnotesCoreTests", dependencies: ["SnotesCore"]),
    ]
)
