// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppLock",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "AppLock", targets: ["AppLock"]),
    ],
    targets: [
        .target(name: "AppLock"),
        .testTarget(name: "AppLockTests", dependencies: ["AppLock"]),
    ]
)
