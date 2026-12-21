import XCTest

final class DashboardNavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    func testDashboardOpensChat() {
        captureDashboardScreenshot()
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")
    }

    func testDashboardOpensProviderConnections() {
        openDashboardRoute(
            "dashboard.providerConnections",
            label: "Sağlayıcı bağlantıları",
            expectedTitle: "Sağlayıcılar"
        )
    }

    func testDashboardOpensWebSearch() {
        openDashboardRoute("dashboard.webSearch", label: "Web araması", expectedTitle: "Web araması")
    }

    func testPrivacyScreenOpensProviderManagement() {
        openDashboardRoute("dashboard.privacyDataFlow", label: "Veri ve gizlilik", expectedTitle: "Veri ve gizlilik")
        tapIdentifier("privacy.manageProviders", label: "Sağlayıcı bağlantılarını yönet")
        XCTAssertTrue(app.navigationBars["Sağlayıcılar"].waitForExistence(timeout: 5))
    }

    func testPrivacyScreenOpensWebSearchManagement() {
        openDashboardRoute("dashboard.privacyDataFlow", label: "Veri ve gizlilik", expectedTitle: "Veri ve gizlilik")
        tapIdentifier("privacy.manageWebSearch", label: "Web araması ayarlarını yönet")
        XCTAssertTrue(app.navigationBars["Web araması"].waitForExistence(timeout: 5))
    }

    private func openDashboardRoute(
        _ identifier: String,
        label: String,
        expectedTitle: String
    ) {
        tapIdentifier(identifier, label: label)
        XCTAssertTrue(app.navigationBars[expectedTitle].waitForExistence(timeout: 5))
    }

    private func tapIdentifier(_ identifier: String, label: String) {
        let identifiedElement = app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch
        if identifiedElement.waitForExistence(timeout: 2) {
            identifiedElement.tap()
            return
        }

        // SwiftUI NavigationLink may expose its visible title but not a
        // descendant Label's accessibility identifier to XCTest.
        let visibleElement = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", label))
            .firstMatch
        XCTAssertTrue(
            visibleElement.waitForExistence(timeout: 8),
            "Neither accessibility identifier \(identifier) nor visible label \(label) was found.\n\(app.debugDescription)"
        )
        visibleElement.tap()
    }

    private func captureDashboardScreenshot() {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "SwiftUICloudDev-Dashboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
