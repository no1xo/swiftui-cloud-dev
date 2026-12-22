import XCTest

final class DashboardNavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    func testDashboardShowsWorkspaceSummary() {
        let header = app.descendants(matching: .any)
            .matching(identifier: "dashboard.header")
            .firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Çalışma alanı"].exists)
        let toolsAndPrivacyHeading = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Araçlar ve gizlilik")).firstMatch
        XCTAssertTrue(scrollUntilExists(toolsAndPrivacyHeading))
        XCTAssertTrue(scrollUntilExists(app.switches["dashboard.keepScreenAwake"]))
    }

    func testDashboardOpensChat() {
        captureDashboardScreenshot()
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")
    }

    func testChatHistoryDrawerOpensAndShowsSearch() {
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")
        let history = app.buttons["chat.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
        XCTAssertTrue(app.navigationBars["Konuşma geçmişi"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.searchFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["chat.history.newConversation"].exists)
    }

    func testChatComposerExposesAccessibleNativeControls() {
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")

        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "chat.messageComposer").firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chat.sendMessage"].exists)
        XCTAssertTrue(app.buttons["chat.archiveMenu"].exists)
        XCTAssertTrue(app.buttons["chat.newConversation"].exists)
    }

    func testStartingNewConversationClearsUnsentDraft() {
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")

        let composer = app.textFields["chat.messageComposer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        composer.tap()
        composer.typeText("unsent draft")
        XCTAssertEqual(composer.value as? String, "unsent draft")

        app.buttons["chat.newConversation"].tap()

        XCTAssertNotEqual(composer.value as? String, "unsent draft")
    }

    func testChatConfigurationPanelExpandsAndCollapses() {
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")

        let toggle = app.buttons["chat.configurationToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.label, "Bağlantı ve model ayarlarını göster")

        toggle.tap()
        let expandedLabel = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Bağlantı ve model ayarlarını gizle"),
            object: toggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expandedLabel], timeout: 5), .completed)

        toggle.tap()
        let collapsedLabel = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Bağlantı ve model ayarlarını göster"),
            object: toggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [collapsedLabel], timeout: 5), .completed)
    }

    func testDashboardOpensDiagnostics() {
        openDashboardRoute("dashboard.diagnostics", label: "Hata kayıtları", expectedTitle: "Hata kayıtları")
    }

    func testDashboardOpensProviderConnections() {
        openDashboardRoute(
            "dashboard.providerConnections",
            label: "Sağlayıcı bağlantıları",
            expectedTitle: "Sağlayıcılar"
        )
    }

    func testProviderScreenShowsConnectionSummary() {
        openDashboardRoute(
            "dashboard.providerConnections",
            label: "Sağlayıcı bağlantıları",
            expectedTitle: "Sağlayıcılar"
        )
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "providers.summary")
            .firstMatch.waitForExistence(timeout: 5))
    }

    func testDiagnosticsScreenShowsSummary() {
        openDashboardRoute("dashboard.diagnostics", label: "Hata kayıtları", expectedTitle: "Hata kayıtları")
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "diagnostics.summary")
            .firstMatch.waitForExistence(timeout: 5))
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

    private func scrollUntilExists(_ element: XCUIElement) -> Bool {
        for _ in 0..<5 {
            if element.exists {
                return true
            }
            app.swipeUp()
        }
        return element.exists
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
        // The dashboard is a vertically scrolling List. Its AI navigation
        // links are below the app-level screen-lock section and are not
        // present in the accessibility tree until the list is scrolled.
        for _ in 0..<5 {
            let identifiedElement = app.descendants(matching: .any)
                .matching(identifier: identifier)
                .firstMatch
            if identifiedElement.exists && identifiedElement.isHittable {
                identifiedElement.tap()
                return
            }

            let visibleElement = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", label))
                .firstMatch
            if visibleElement.exists && visibleElement.isHittable {
                visibleElement.tap()
                return
            }

            app.swipeUp()
        }

        XCTFail(
            "Could not find a hittable control with accessibility identifier \\(identifier) or visible label \\(label) after scrolling.\\n\\(app.debugDescription)"
        )
    }

    private func captureDashboardScreenshot() {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "SwiftUICloudDev-Dashboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
