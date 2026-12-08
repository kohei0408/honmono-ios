// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HonmonoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HonmonoCore", targets: ["HonmonoCore"])
    ],
    targets: [
        .target(name: "HonmonoCore", path: "Sources/HonmonoCore"),
        .testTarget(name: "HonmonoCoreTests", dependencies: ["HonmonoCore"], path: "Tests/HonmonoCoreTests")
    ]
)
