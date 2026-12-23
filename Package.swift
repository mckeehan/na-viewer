// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NAViewer",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TaskPaperKit"),
        .executableTarget(name: "NAViewer", dependencies: ["TaskPaperKit"]),
        .testTarget(name: "TaskPaperKitTests", dependencies: ["TaskPaperKit"]),
    ]
)
