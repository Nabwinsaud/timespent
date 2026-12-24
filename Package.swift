// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Timespent",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Timespent"),
        .testTarget(name: "TimespentTests", dependencies: ["Timespent"]),
    ]
)
