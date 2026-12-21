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

    func testInferenceConfigurationRejectsTemperatureOutsideRange() {
        XCTAssertFalse(InferenceConfiguration(temperature: 2.1).isValid)
    }

    func testLegacyTokenLimitFieldsAreIgnoredWhenDecodingConfiguration() throws {
        let data = Data(#"{"contextSize":4096,"maximumOutputTokens":512,"temperature":0.4}"#.utf8)
        let configuration = try JSONDecoder().decode(InferenceConfiguration.self, from: data)

        XCTAssertEqual(configuration, InferenceConfiguration(temperature: 0.4))
        let encoded = try JSONEncoder().encode(configuration)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(object["contextSize"])
        XCTAssertNil(object["maximumOutputTokens"])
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

