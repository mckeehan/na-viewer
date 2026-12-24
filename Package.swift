// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NAViewer",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TaskPaperKit"),
        // The web API's requests and answers, and the page for phones, which is built into the program.
        .target(name: "NAWeb", dependencies: ["TaskPaperKit"], resources: [.embedInCode("Page")]),
        .executableTarget(name: "NAViewer", dependencies: ["TaskPaperKit", "NAWeb"]),
        // Copies Jira items into a todo file; see "Jira" in the README.
        .target(name: "JiraImport", dependencies: ["TaskPaperKit"]),
        .executableTarget(name: "jira-to-na", dependencies: ["JiraImport"]),
        .testTarget(name: "TaskPaperKitTests", dependencies: ["TaskPaperKit"]),
        .testTarget(name: "NAWebTests", dependencies: ["NAWeb"]),
        .testTarget(name: "JiraImportTests", dependencies: ["JiraImport"]),
    ]
)
