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
    dependencies: [
        .package(
            url: "https://github.com/MrKai77/Luminare.git",
            revision: "7958d31278ad054abf0a7cf19e5ae700399a812f"
        )
    ],
    targets: [
        .executableTarget(
            name: "Trace",
            dependencies: [
                .product(name: "Luminare", package: "Luminare")
            ],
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
