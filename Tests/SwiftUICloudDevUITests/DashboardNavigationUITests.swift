import XCTest

final class DashboardNavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    func testDashboardOpensChat() {
        openDashboardRoute("dashboard.chat", expectedTitle: "Sohbet")
    }

    func testDashboardOpensProviderConnections() {
        openDashboardRoute("dashboard.providerConnections", expectedTitle: "Sağlayıcılar")
    }

    func testDashboardOpensWebSearch() {
        openDashboardRoute("dashboard.webSearch", expectedTitle: "Web araması")
    }

    func testPrivacyScreenOpensProviderManagement() {
        openDashboardRoute("dashboard.privacyDataFlow", expectedTitle: "Veri ve gizlilik")
        tapIdentifier("privacy.manageProviders")
        XCTAssertTrue(app.navigationBars["Sağlayıcılar"].waitForExistence(timeout: 5))
    }

    func testPrivacyScreenOpensWebSearchManagement() {
        openDashboardRoute("dashboard.privacyDataFlow", expectedTitle: "Veri ve gizlilik")
        tapIdentifier("privacy.manageWebSearch")
        XCTAssertTrue(app.navigationBars["Web araması"].waitForExistence(timeout: 5))
    }

    private func openDashboardRoute(_ identifier: String, expectedTitle: String) {
        tapIdentifier(identifier)
        XCTAssertTrue(app.navigationBars[expectedTitle].waitForExistence(timeout: 5))
    }

    private func tapIdentifier(_ identifier: String) {
        let element = app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8), "Missing accessibility identifier: \(identifier)")
        element.tap()
    }
}
