// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TOReachability",
    platforms: [
        .iOS(.v15),
        .tvOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "TOReachability",
            targets: ["TOReachability"]
        )
    ],
    targets: [
        .target(
            name: "TOReachability",
            path: "TOReachability",
            publicHeadersPath: ".",
            linkerSettings: [.linkedFramework("SystemConfiguration")]
        ),
        .testTarget(
            name: "TOReachabilityTests",
            dependencies: ["TOReachability"],
            path: "Tests/TOReachabilityTests"
        ),
        .testTarget(
            name: "TOReachabilitySwiftTests",
            dependencies: ["TOReachability"],
            path: "Tests/TOReachabilitySwiftTests"
        )
    ]
)
