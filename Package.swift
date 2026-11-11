// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Trace",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Trace", targets: ["Trace"])
    ],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "Trace",
            dependencies: [],
            path: "Sources/Trace",
            resources: [
                .process("Resources/trace-app-icon.svg"),
                .process("Resources/logo.png"),
                .process("Resources/ThirdPartyNotices.txt"),
                .copy("Resources/WorkspaceWeb"),
                .process("trace-logo-dark.png"),
                .process("trace-logo-light.png")
            ]
        ),
        .testTarget(
            name: "TraceTests",
            dependencies: ["Trace"],
            path: "Tests/TraceTests"
        )
    ]
)
