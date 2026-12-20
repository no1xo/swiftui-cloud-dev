import XCTest
@testable import SwiftUICloudDev

final class DomainModelTests: XCTestCase {
    func testModelFormatsExposeGGUFAndMLX() {
        XCTAssertEqual(
            Set(ModelFormat.allCases),
            Set([.gguf, .mlx])
        )
    }

    func testModelDescriptorPreservesFormatAndLocation() {
        let model = ModelDescriptor(
            displayName: "Tiny model",
            format: .gguf,
            localPath: "/models/tiny.gguf",
            sizeInBytes: 1_024
        )

        XCTAssertEqual(model.format, .gguf)
        XCTAssertEqual(model.localPath, "/models/tiny.gguf")
        XCTAssertEqual(model.sizeInBytes, 1_024)
    }

    func testDefaultInferenceConfigurationIsValid() {
        XCTAssertTrue(InferenceConfiguration.defaults.isValid)
    }

    func testInferenceConfigurationRejectsOutputLargerThanContext() {
        let configuration = InferenceConfiguration(
            contextSize: 1024,
            maximumOutputTokens: 2048,
            temperature: 0.7
        )

        XCTAssertFalse(configuration.isValid)
    }

    func testInferenceConfigurationRejectsTemperatureOutsideRange() {
        let configuration = InferenceConfiguration(
            contextSize: 2048,
            maximumOutputTokens: 512,
            temperature: 2.1
        )

        XCTAssertFalse(configuration.isValid)
    }

    func testDefaultServerConfigurationIsValidAndKeepsNetworkAccessDisabled() {
        XCTAssertTrue(ServerConfiguration.defaults.isValid)
        XCTAssertFalse(ServerConfiguration.defaults.allowsLocalNetworkAccess)
    }

    func testServerConfigurationCanExplicitlyOptIntoLocalNetworkAccess() {
        let configuration = ServerConfiguration(
            port: 8080,
            allowsLocalNetworkAccess: true
        )

        XCTAssertTrue(configuration.isValid)
        XCTAssertTrue(configuration.allowsLocalNetworkAccess)
    }

    func testServerConfigurationRejectsZeroPort() {
        XCTAssertFalse(
            ServerConfiguration(port: 0, allowsLocalNetworkAccess: false).isValid
        )
    }
}
