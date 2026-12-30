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

    func testChatHistoryDrawerOpensAndShowsSearch() {
        openDashboardRoute("dashboard.chat", label: "Sohbet", destinationIdentifier: "chat.messageComposer")
        let history = app.buttons["chat.history"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
        XCTAssertTrue(app.searchFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["chat.history.newConversation"].exists)
    }

    func testChatComposerExposesAccessibleNativeControls() {
        captureDashboardScreenshot()
        openDashboardRoute(
            "dashboard.chat",
            label: "Sohbet",
            destinationIdentifier: "chat.messageComposer"
        )

        let composer = app.descendants(matching: .any)
            .matching(identifier: "chat.messageComposer")
            .firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "The Chat destination must expose its message composer.")
        XCTAssertTrue(app.buttons["chat.sendMessage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chat.archiveMenu"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["chat.newConversation"].waitForExistence(timeout: 5))
    }

    func testStartingNewConversationClearsUnsentDraft() {
        openDashboardRoute("dashboard.chat", label: "Sohbet", destinationIdentifier: "chat.messageComposer")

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
        openDashboardRoute("dashboard.chat", label: "Sohbet", destinationIdentifier: "chat.messageComposer")

        let expandedToggle = app.buttons["chat.configurationToggle"]
        XCTAssertTrue(expandedToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(expandedToggle.label, "Bağlantı ve model ayarlarını göster")

        let configure = app.buttons["chat.emptyState.configure"]
        XCTAssertTrue(configure.waitForExistence(timeout: 5))
        configure.tap()

        let expandedLabel = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Bağlantı ve model ayarlarını gizle"),
            object: expandedToggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expandedLabel], timeout: 5), .completed)

        expandedToggle.tap()
        let collapsedLabel = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Bağlantı ve model ayarlarını göster"),
            object: expandedToggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [collapsedLabel], timeout: 5), .completed)

        expandedToggle.tap()
        let expandedAgain = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Bağlantı ve model ayarlarını gizle"),
            object: expandedToggle
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expandedAgain], timeout: 5), .completed)
    }

    func testDashboardOpensDiagnostics() {
        openDashboardRoute("dashboard.diagnostics", label: "Hata kayıtları", destinationIdentifier: "diagnostics.summary")
    }

    func testDashboardOpensProviderConnections() {
        openDashboardRoute(
            "dashboard.providerConnections",
            label: "Sağlayıcı bağlantıları",
            destinationIdentifier: "providers.summary"
        )
    }

    func testDashboardOpensWebSearch() {
        openDashboardRoute(
            "dashboard.webSearch",
            label: "Web araması",
            destinationIdentifier: "webSearch.endpointURL"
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
        openDashboardRoute("dashboard.privacyDataFlow", label: "Veri ve gizlilik", destinationIdentifier: "privacy.manageProviders")
        tapIdentifier("privacy.manageProviders", label: "Sağlayıcı bağlantılarını yönet")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "providers.summary").firstMatch.waitForExistence(timeout: 5))
    }

    func testPrivacyScreenOpensWebSearchManagement() {
        openDashboardRoute("dashboard.privacyDataFlow", label: "Veri ve gizlilik", destinationIdentifier: "privacy.manageWebSearch")
        tapIdentifier("privacy.manageWebSearch", label: "Web araması ayarlarını yönet")
        XCTAssertTrue(scrollUntilHittable(app.textFields["webSearch.endpointURL"]))
    }

    func testChatComposerRemainsAccessibleAtAccessibilityDynamicType() {
        app.terminate()
        launchApp(contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL")
        openDashboardRoute("dashboard.chat", label: "Sohbet", destinationIdentifier: "chat.messageComposer")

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
        openDashboardRoute("dashboard.chat", label: "Sohbet", destinationIdentifier: "chat.messageComposer")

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
            destinationIdentifier: "providers.summary"
        )
        tapIdentifier("providers.addConnection", label: "Bağlantı ekle")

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
        openDashboardRoute("dashboard.webSearch", label: "Web araması", destinationIdentifier: "webSearch.endpointURL")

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
            let collectionView = app.collectionViews.firstMatch
            if collectionView.exists {
                collectionView.swipeUp()
            } else if table.exists {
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
        let collectionView = app.collectionViews.firstMatch
        let table = app.tables.firstMatch
        let scrollView = app.scrollViews.firstMatch

        for _ in 0..<12 {
            if element.exists {
                return true
            }
            if collectionView.exists {
                collectionView.swipeUp()
            } else if table.exists {
                table.swipeUp()
            } else if scrollView.exists {
                scrollView.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        return element.exists
    }

    private func openDashboardRoute(
        _ identifier: String,
        label: String,
        destinationIdentifier: String
    ) {
        tapIdentifier(identifier, label: label)
        let destination = app.descendants(matching: .any)
            .matching(identifier: destinationIdentifier)
            .firstMatch
        XCTAssertTrue(
            scrollUntilHittable(destination),
            "Route \(identifier) did not expose a reachable destination control \(destinationIdentifier).\n\(app.debugDescription)"
        )
    }

    private func tapIdentifier(_ identifier: String, label: String) {
        let identifiedElement = app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch

        // Dashboard List rows may not enter the accessibility tree until the
        // collection view is scrolled. Once present and hittable, tap directly.
        for _ in 0..<6 {
            if identifiedElement.exists {
                if identifiedElement.isHittable {
                    identifiedElement.tap()
                    return
                }

                let viewport = app.frame
                let targetFrame = identifiedElement.frame
                if targetFrame.maxY < viewport.minY {
                    app.swipeDown()
                } else if targetFrame.minY > viewport.maxY {
                    app.swipeUp()
                } else {
                    break
                }
            } else {
                app.swipeUp()
            }
        }

        XCTFail(
            "Control \(identifier) (\(label)) is missing or not hittable.\n\(app.debugDescription)"
        )
    }

    private func captureDashboardScreenshot() {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "SwiftUICloudDev-Dashboard"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
