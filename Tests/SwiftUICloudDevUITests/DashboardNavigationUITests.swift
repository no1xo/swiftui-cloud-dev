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
        // Assert the destination by its primary control rather than depending
        // on NavigationSplitView's compact navigation-bar accessibility node.
        tapIdentifier("dashboard.chat", label: "Sohbet")

        let composer = app.descendants(matching: .any)
            .matching(identifier: "chat.messageComposer")
            .firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "The Chat destination must expose its message composer.")
        XCTAssertTrue(app.buttons["chat.sendMessage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chat.archiveMenu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chat.newConversation"].waitForExistence(timeout: 5))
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
        // Center the dashboard row before tapping: XCTest can report a
        // partially visible List row as hittable even when its tap point is
        // clipped by the scroll viewport.
        tapIdentifier("dashboard.webSearch", label: "Web araması")

        let destination = app.navigationBars["Web araması"]
        XCTAssertTrue(
            destination.waitForExistence(timeout: 5),
            "The dashboard route must open the Web Search destination.\n\(app.debugDescription)"
        )

        let endpoint = app.textFields["webSearch.endpointURL"]
        XCTAssertTrue(
            endpoint.waitForExistence(timeout: 10),
            "The Web Search destination must expose its endpoint field."
        )
        XCTAssertTrue(
            scrollUntilHittable(endpoint),
            "The Web Search endpoint field must be reachable."
        )

        let enabled = app.switches["webSearch.enabled"]
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertTrue(scrollUntilHittable(enabled))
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

    private func scrollUntilHittable(_ element: XCUIElement, in container: XCUIElement) -> Bool {
        for _ in 0..<12 {
            if element.exists && element.isHittable {
                return true
            }
            guard container.exists else { return false }
            container.swipeUp()
        }
        return element.exists && element.isHittable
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
            if identifiedElement.exists {
                let viewport = app.frame
                let center = identifiedElement.frame.midY
                let tolerance = viewport.height * 0.12

                // Keep the row's tap point away from the clipped top/bottom
                // edges of the scrolling dashboard List.
                if center > viewport.midY + tolerance {
                    app.swipeUp()
                    continue
                }
                if center < viewport.midY - tolerance {
                    app.swipeDown()
                    continue
                }
                if identifiedElement.isHittable {
                    identifiedElement.tap()
                    return
                }
            }

            let visibleElement = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", label))
                .firstMatch
            if visibleElement.exists && visibleElement.isHittable {
                let viewport = app.frame
                let center = visibleElement.frame.midY
                let tolerance = viewport.height * 0.12
                if center > viewport.midY + tolerance {
                    app.swipeUp()
                    continue
                }
                if center < viewport.midY - tolerance {
                    app.swipeDown()
                    continue
                }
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
