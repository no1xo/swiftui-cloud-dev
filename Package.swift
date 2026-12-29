// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftUICloudDevCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v13)
    ],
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
            exclude: [
                "AppModel.swift",
                "ContentView.swift",
                "Privacy",
                "Services/HTTPJSONSearchAdapter.swift",
                "Services/IOSResourceMonitor.swift",
                "Services/KeychainCredentialStore.swift",
                "Services/OpenAIChatToolClient.swift",
                "Services/ProviderConnectionRepository.swift",
                "Services/ProviderModelCatalog.swift",
                "SwiftUICloudDevApp.swift",
                "Views"
            ],
            sources: [
                "Domain",
                "Application",
                "Services/FileConversationRepository.swift",
                "Services/ConversationArchiveCodec.swift",
                "Services/ToolCallGate.swift",
                "Services/ToolOrchestrator.swift",
                "Services/OpenAIChatToolAdapter.swift",
                "Services/CredentialContracts.swift",
                "Services/OpenAIChatCompletionsEngine.swift"
            ]
        ),
        .testTarget(
            name: "SwiftUICloudDevCoreTests",
            dependencies: ["SwiftUICloudDevCore"],
            path: "Tests/SwiftUICloudDevCoreTests"
        ),
        .testTarget(
            name: "SwiftUICloudDevToolTests",
            dependencies: ["SwiftUICloudDevCore"],
            path: "Tests/SwiftUICloudDevTests",
            exclude: [
                "AppModelTests.swift",
                "ApplicationContractTests.swift",
                "ChatRuntimeTests.swift",
                "DomainModelTests.swift",
                "FileConversationRepositoryTests.swift",
                "HTTPJSONSearchAdapterTests.swift",
                "IOSResourceMonitorTests.swift",
                "KeychainCredentialStoreTests.swift",
                "LegalAcknowledgementTests.swift",
                "ModelResourceAssessmentTests.swift",
                "MultimodalAttachmentTests.swift",
                "OpenAIChatToolClientTests.swift",
                "ProviderConfigurationTests.swift",
                "ProviderConnectionRepositoryTests.swift",
                "ProviderModelCatalogTests.swift"
            ],
            sources: [
                "ToolContractsTests.swift",
                "ToolCallGateTests.swift",
                "ToolOrchestratorTests.swift",
                "OpenAIChatToolAdapterTests.swift",
                "ToolRuntimeLoopTests.swift",
                "CompositionRootApprovalTests.swift",
                "OpenAIChatCompletionsEngineTests.swift"
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
