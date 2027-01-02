import XCTest

final class DashboardNavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        launchApp()
    }

    private func launchApp(contentSizeCategory: String? = nil) {
        app = XCUIApplication()
        if let contentSizeCategory {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                contentSizeCategory
            ]
        }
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
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 10),
            "The composer must become first responder before typing."
        )

        let expectedDraft = "unsentdraft"
        composer.typeText(expectedDraft)
        let draftPublished = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", expectedDraft),
            object: composer
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [draftPublished], timeout: 10),
            .completed,
            "Composer did not publish the complete unsent draft."
        )

        app.buttons["chat.dismissKeyboard"].tap()
        app.buttons["chat.newConversation"].tap()

        let draftCleared = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", expectedDraft),
            object: composer
        )
        XCTAssertEqual(XCTWaiter.wait(for: [draftCleared], timeout: 5), .completed)
    }

    func testEmptyChatOffersDirectAccessToConnectionConfiguration() {
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")

        let configure = app.buttons["chat.emptyState.configure"]
        XCTAssertTrue(configure.waitForExistence(timeout: 5))
        configure.tap()

        let expandedToggle = app.buttons["chat.configurationToggle"]
        let expandedLabel = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Bağlantı ve model ayarlarını gizle"),
            object: expandedToggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expandedLabel], timeout: 5), .completed)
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
        // Wait for the NavigationSplitView detail transition before querying
        // controls that are created with the destination Form.
        openDashboardRoute("dashboard.webSearch", label: "Web araması", expectedTitle: "Web araması")
        let endpoint = app.textFields["webSearch.endpointURL"]
        XCTAssertTrue(endpoint.waitForExistence(timeout: 5), "The Web Search destination must expose its unique endpoint field.")
        XCTAssertTrue(scrollUntilHittable(endpoint))
        let enabled = app.descendants(matching: .any).matching(identifier: "webSearch.enabled").firstMatch
        XCTAssertTrue(scrollUntilHittable(enabled), "The Web Search destination must expose its enable control.")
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

    func testChatComposerRemainsAccessibleAtAccessibilityDynamicType() {
        app.terminate()
        launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")

        let composer = app.descendants(matching: .any)
            .matching(identifier: "chat.messageComposer")
            .firstMatch
        let attachmentButton = app.buttons["chat.addAttachment"]
        let sendButton = app.buttons["chat.sendMessage"]

        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        XCTAssertTrue(attachmentButton.waitForExistence(timeout: 5))
        XCTAssertTrue(sendButton.waitForExistence(timeout: 5))
        XCTAssertTrue(composer.isHittable, "Composer must remain reachable at the largest accessibility text size.")
        XCTAssertTrue(attachmentButton.isHittable, "Attachment action must remain reachable at the largest accessibility text size.")
        XCTAssertTrue(sendButton.isHittable, "Send action must remain reachable at the largest accessibility text size.")
    }


    func testChatConfigurationRemainsAccessibleAtAccessibilityDynamicType() {
        app.terminate()
        launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        openDashboardRoute("dashboard.chat", label: "Sohbet", expectedTitle: "Sohbet")

        let configurationToggle = app.buttons["chat.configurationToggle"]
        XCTAssertTrue(configurationToggle.waitForExistence(timeout: 5))
        XCTAssertTrue(configurationToggle.isHittable)
        XCTAssertEqual(configurationToggle.label, "Bağlantı ve model ayarlarını göster")

        configurationToggle.tap()

        let setupGuidance = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "Önce Ayarlar")
        ).firstMatch
        XCTAssertTrue(
            setupGuidance.waitForExistence(timeout: 5),
            "The expanded configuration panel must expose provider setup guidance at the largest accessibility text size."
        )
    }

    func testProviderConnectionFormRemainsAccessibleAtAccessibilityDynamicType() {
        app.terminate()
        launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        openDashboardRoute(
            "dashboard.providerConnections",
            label: "Sağlayıcı bağlantıları",
            expectedTitle: "Sağlayıcılar"
        )
        tapIdentifier("providers.addConnection", label: "Bağlantı ekle")
        XCTAssertTrue(app.navigationBars["Yeni bağlantı"].waitForExistence(timeout: 5))

        let providerPicker = app.descendants(matching: .any)
            .matching(identifier: "providers.providerPicker").firstMatch
        let connectionName = app.textFields["providers.connectionName"]
        let apiKey = app.secureTextFields["providers.apiKey"]

        XCTAssertTrue(providerPicker.waitForExistence(timeout: 5))
        XCTAssertTrue(scrollUntilHittable(connectionName))
        XCTAssertTrue(scrollUntilHittable(apiKey))
        XCTAssertTrue(app.buttons["providers.saveConnection"].exists)
    }

    func testWebSearchSettingsRemainAccessibleAtAccessibilityDynamicType() {
        app.terminate()
        launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        openDashboardRoute("dashboard.webSearch", label: "Web araması", expectedTitle: "Web araması")

        let enabled = app.switches["webSearch.enabled"]
        let endpoint = app.textFields["webSearch.endpointURL"]
        let queryParameter = app.textFields["webSearch.queryParameter"]

        XCTAssertTrue(scrollUntilHittable(enabled))
        XCTAssertTrue(scrollUntilHittable(endpoint))
        XCTAssertTrue(scrollUntilHittable(queryParameter))
        XCTAssertTrue(app.buttons["webSearch.testEndpoint"].exists)
    }

    func testDashboardAndPrivacyNavigationRemainAccessibleAtAccessibilityDynamicType() {
        app.terminate()
        launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        let dashboardHeader = app.descendants(matching: .any).matching(identifier: "dashboard.header").firstMatch
        XCTAssertTrue(dashboardHeader.waitForExistence(timeout: 5))
        let dashboard = app.descendants(matching: .any).matching(identifier: "dashboard.content").firstMatch
        XCTAssertTrue(dashboard.waitForExistence(timeout: 5))
        XCTAssertTrue(scrollUntilHittable(app.switches["dashboard.keepScreenAwake"], in: dashboard),
                      "Dashboard preference must remain reachable at the largest accessibility text size.")

        // Reset scroll position before verifying a route located above the preference.
        app.terminate()
        launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        let reloadedHeader = app.descendants(matching: .any).matching(identifier: "dashboard.header").firstMatch
        XCTAssertTrue(reloadedHeader.waitForExistence(timeout: 5))
        let reloadedDashboard = app.descendants(matching: .any).matching(identifier: "dashboard.content").firstMatch
        XCTAssertTrue(reloadedDashboard.waitForExistence(timeout: 5))
        let privacyRoute = app.buttons["dashboard.privacyDataFlow"]
        XCTAssertTrue(scrollUntilHittable(privacyRoute, in: reloadedDashboard),
                      "Privacy navigation must remain reachable at the largest accessibility text size.")
        privacyRoute.tap()
        XCTAssertTrue(app.navigationBars["Veri ve gizlilik"].waitForExistence(timeout: 5))
        let privacy = app.descendants(matching: .any).matching(identifier: "privacy.dataFlow").firstMatch
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        let providerManagement = app.descendants(matching: .any).matching(identifier: "privacy.manageProviders").firstMatch
        let webSearchManagement = app.descendants(matching: .any).matching(identifier: "privacy.manageWebSearch").firstMatch
        XCTAssertTrue(
            scrollUntilHittable(
                providerManagement,
                matchingLabel: "Sağlayıcı bağlantılarını yönet",
                in: privacy
            ),
            "Provider-management navigation must remain reachable at the largest accessibility text size.\n\(app.debugDescription)"
        )
        XCTAssertTrue(
            scrollUntilHittable(
                webSearchManagement,
                matchingLabel: "Web araması ayarlarını yönet",
                in: privacy
            ),
            "Web-search management navigation must remain reachable at the largest accessibility text size.\n\(app.debugDescription)"
        )
    }

    private func scrollUntilHittable(
        _ element: XCUIElement,
        matchingLabel label: String? = nil,
        in container: XCUIElement
    ) -> Bool {
        // SwiftUI may expose a NavigationLink's localized label even when its
        // explicit identifier is not propagated to the accessibility element.
        let labeledElement = label.map { value in
            container.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", value))
                .firstMatch
        }

        // Accessibility-sized text can make the privacy List substantially
        // taller than its default layout. Keep scrolling bounded while checking
        // both the stable identifier and, when supplied, the user-facing label.
        for _ in 0..<20 {
            if element.exists && element.isHittable { return true }
            if let labeledElement, labeledElement.exists && labeledElement.isHittable { return true }
            guard container.exists else { return false }
            container.swipeUp()
        }
        return (element.exists && element.isHittable)
            || (labeledElement?.exists == true && labeledElement?.isHittable == true)
    }

    private func scrollUntilHittable(_ element: XCUIElement) -> Bool {
        let table = app.tables.firstMatch
        let scrollView = app.scrollViews.firstMatch

        for _ in 0..<12 {
            if element.exists && element.isHittable {
                return true
            }

            // SwiftUI Form is exposed as a table on some iOS/Xcode versions
            // and as a scroll view on others. Swipe the actual form container
            // instead of relying on a gesture routed from the application root.
            if table.exists {
                table.swipeUp()
            } else if scrollView.exists {
                scrollView.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        return element.exists && element.isHittable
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
            "Could not find a hittable control with accessibility identifier \(identifier) or visible label \(label) after scrolling.\n\(app.debugDescription)"
        )
    }

    private func captureDashboardScreenshot() {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "SwiftUICloudDev-Dashboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
