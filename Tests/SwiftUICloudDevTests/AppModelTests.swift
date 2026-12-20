import XCTest
@testable import SwiftUICloudDev

final class AppModelTests: XCTestCase {
    func testDefaultContentIsConfigured() {
        let model = AppModel()

        XCTAssertEqual(model.title, "SwiftUI Cloud Dev")
        XCTAssertEqual(model.subtitle, "Cloud-first SwiftUI workspace")
    }
}
