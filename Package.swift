// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftUICloudDevCore",
    products: [
        .library(
            name: "SwiftUICloudDevCore",
            targets: ["SwiftUICloudDevCore"]
        )
    ],
    targets: [
        .target(
            name: "SwiftUICloudDevCore",
            path: "App",
            sources: [
                "Domain",
                "Application",
                "Services/FileConversationRepository.swift"
            ]
        ),
        .testTarget(
            name: "SwiftUICloudDevCoreTests",
            dependencies: ["SwiftUICloudDevCore"],
            path: "Tests/SwiftUICloudDevCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
