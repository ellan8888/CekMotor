// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MotorCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "MotorCore", targets: ["MotorCore"])
    ],
    targets: [
        .target(name: "MotorCore"),
        .testTarget(name: "MotorCoreTests", dependencies: ["MotorCore"])
    ]
)
