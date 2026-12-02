import XCTest

final class PocketFinancerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testOnboardingReachesDirectReviewProcessingDetailsAndConfirmation() throws {
        let app = launchResetApp()
        completeOnboarding(in: app)

        XCTAssertTrue(app.descendants(matching: .any)["monthly-summary"].waitForExistence(timeout: 8))

        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 10))
        transactionsTab.tap()
        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 10))

        importSampleAlert(in: app)

        let reviewRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Needs review")
        ).firstMatch
        XCTAssertTrue(waitForHittable(reviewRow, timeout: 10))
        reviewRow.tap()

        // Direct navigation to SMS-grounded Review screen
        XCTAssertTrue(app.navigationBars["Review transaction"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textViews["review-source-evidence"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["review-field-chip-amount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["review-field-chip-direction"].exists)
        XCTAssertTrue(app.buttons["review-field-chip-account"].exists)
        XCTAssertTrue(app.buttons["review-field-chip-counterparty"].exists)

        // Verify "Why review?" disclosure leads to Processing details ("What Happened")
        let whyToggle = app.buttons["review-why-toggle"]
        XCTAssertTrue(waitForHittable(whyToggle, timeout: 5))
        whyToggle.tap()

        let processingLink = app.buttons["open-processing-details"]
        XCTAssertTrue(scrollToHittable(processingLink, in: app, maximumSwipes: 3))
        processingLink.tap()

        XCTAssertTrue(app.navigationBars["What Happened"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["review-outcome"].waitForExistence(timeout: 5))

        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(waitForHittable(backButton, timeout: 5))
        backButton.tap()
        XCTAssertTrue(app.navigationBars["Review transaction"].waitForExistence(timeout: 10))

        if whyToggle.exists && whyToggle.isHittable {
            whyToggle.tap()
            _ = processingLink.waitForNonExistence(timeout: 3)
        }

        // Assign required fields via quick-choice chips from deterministic analyzer hints
        for identifier in [
            "review-quick-amount-0",
            "review-quick-direction-0",
            "review-quick-account-0",
        ] {
            let chip = app.buttons[identifier]
            XCTAssertTrue(
                scrollToHittable(chip, in: app, maximumSwipes: 6),
                "Expected quick-choice chip \(identifier) to be hittable"
            )
            chip.tap()
        }

        let confirmButton = app.buttons["review-confirm-transaction"]
        XCTAssertTrue(scrollToHittable(confirmButton, in: app, maximumSwipes: 6))
        XCTAssertTrue(confirmButton.isEnabled)
        confirmButton.tap()

        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 10))
        XCTAssertTrue(reviewRow.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testDirectReviewRejectRemovesAlertFromNeedsReview() throws {
        let app = launchResetApp(completedOnboarding: true, confirmedCurrency: "INR")
        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 15))
        transactionsTab.tap()
        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 10))

        importSampleAlert(in: app)

        let reviewRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Needs review")
        ).firstMatch
        XCTAssertTrue(waitForHittable(reviewRow, timeout: 10))
        reviewRow.tap()

        XCTAssertTrue(app.navigationBars["Review transaction"].waitForExistence(timeout: 10))
        let rejectButton = app.buttons["review-reject-alert"]
        XCTAssertTrue(scrollToHittable(rejectButton, in: app, maximumSwipes: 8))
        rejectButton.tap()

        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 10))
        XCTAssertTrue(reviewRow.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAccountFilterMenuShowsPillFiltersTransactionsAndClears() throws {
        let app = launchResetApp(completedOnboarding: true, confirmedCurrency: "INR")
        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 15))
        transactionsTab.tap()
        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 10))

        let filterMenu = app.buttons["account-filter-menu"]
        XCTAssertFalse(filterMenu.exists)

        // First account + transaction (default sample alert: HDFC a/c XXXXXX0000 at Demo Store)
        importSampleAlert(in: app)
        confirmFirstNeedsReviewAlert(in: app)

        // Still only 1 account and no unassigned transactions -> filter stays hidden
        XCTAssertFalse(filterMenu.waitForExistence(timeout: 2))

        // Second account + transaction (ICICI card XX4321 at Coffee House)
        importAlert(
            in: app,
            sender: "AX-ICICIB",
            body: "ICICI Bank: Rs.250.00 debited from card XX4321 on 06-08-2026 at Coffee House."
        )
        confirmFirstNeedsReviewAlert(in: app)

        // With 2 distinct accounts, the toolbar filter menu becomes visible
        XCTAssertTrue(waitForHittable(filterMenu, timeout: 10))
        filterMenu.tap()

        // Pick the account option for suffix 4321
        let iciciOption = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "4321")
        ).firstMatch
        XCTAssertTrue(waitForHittable(iciciOption, timeout: 8))
        iciciOption.tap()

        // Active filter pill appears and list filters to the 4321 (Rs.250) transaction only
        let filterPill = app.descendants(matching: .any)["active-account-filter-pill"]
        XCTAssertTrue(filterPill.waitForExistence(timeout: 8))
        let iciciRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "250")
        ).firstMatch
        let hdfcRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "500")
        ).firstMatch
        XCTAssertTrue(iciciRow.waitForExistence(timeout: 5))
        XCTAssertTrue(hdfcRow.waitForNonExistence(timeout: 5))

        // Clear the filter via the pill's clear button
        let clearButton = app.buttons["clear-account-filter-button"]
        XCTAssertTrue(waitForHittable(clearButton, timeout: 5))
        clearButton.tap()

        XCTAssertTrue(filterPill.waitForNonExistence(timeout: 5))
        XCTAssertTrue(iciciRow.waitForExistence(timeout: 5))
        XCTAssertTrue(hdfcRow.waitForExistence(timeout: 5))
    }

    @MainActor
    func testPrivacyShieldClearsOnLaunchAndReactivation() throws {
        let app = launchResetApp(completedOnboarding: true)
        let privacyShield = app.descendants(matching: .any)["privacy-shield"]
        let homeTab = app.tabBars.buttons["Home"]

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(waitForHittable(homeTab, timeout: 15))
        XCTAssertTrue(privacyShield.waitForNonExistence(timeout: 3))

        XCUIDevice.shared.press(.home)
        let enteredBackground =
            app.wait(for: .runningBackgroundSuspended, timeout: 5)
            || app.wait(for: .runningBackground, timeout: 2)
        XCTAssertTrue(enteredBackground)

        app.activate()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(privacyShield.waitForNonExistence(timeout: 5))
        XCTAssertTrue(waitForHittable(homeTab, timeout: 10))
    }

    @MainActor
    func testSettingsExposesCurrencyDiagnosticsPrivacyAndScopedErasure() throws {
        let app = launchResetApp()
        completeOnboarding(in: app)

        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(waitForHittable(settingsTab, timeout: 10))
        settingsTab.tap()

        XCTAssertTrue(app.staticTexts["Money and locale"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["On-device intelligence"].waitForExistence(timeout: 5))
        let strictToggle = app.switches["settings-strict-span-coordinates"]
        XCTAssertTrue(strictToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(strictToggle.value as? String, "0")
        strictToggle.switches.firstMatch.tap()
        if strictToggle.value as? String != "1" {
            strictToggle.tap()
        }
        XCTAssertEqual(strictToggle.value as? String, "1")
        strictToggle.switches.firstMatch.tap()
        if strictToggle.value as? String != "0" {
            strictToggle.tap()
        }
        XCTAssertEqual(strictToggle.value as? String, "0")
        XCTAssertTrue(reveal(app.staticTexts["Local inbox diagnostics"], in: app))

        let eraseButton = app.buttons["erase-all-data"]
        XCTAssertTrue(reveal(eraseButton, in: app))
    }

    @MainActor
    func testUnavailableStoreFailsClosedAndExplainsPreservation() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing-store-unavailable",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        app.launch()

        XCTAssertTrue(app.staticTexts["store-unavailable-title"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["store-unavailable-preservation-message"].exists)
        XCTAssertTrue(app.buttons["retry-local-store"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.buttons["erase-all-data"].exists)
    }

    @MainActor
    func testProtectedStoreOpeningHasVisibleStartupState() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing-hold-store-open",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        app.launch()

        XCTAssertTrue(app.staticTexts["store-loading-title"].waitForExistence(timeout: 5))
        app.terminate()

        app.launchArguments = [
            "--ui-testing-reset",
            "--ui-testing-extractor-unavailable",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["Your finances stay yours"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func importSampleAlert(in app: XCUIApplication) {
        importAlert(in: app, sender: nil, body: nil)
    }

    @MainActor
    private func importAlert(in app: XCUIApplication, sender: String?, body: String?) {
        let importButton = app.buttons["import-alert-button"]
        XCTAssertTrue(waitForHittable(importButton, timeout: 10))
        importButton.tap()

        let manualBody = app.textViews["manual-body"]
        if !manualBody.waitForExistence(timeout: 10) {
            XCTAssertTrue(waitForHittable(importButton, timeout: 5))
            importButton.tap()
            XCTAssertTrue(manualBody.waitForExistence(timeout: 10))
        }
        let manualSender = app.textFields["manual-sender"]
        XCTAssertTrue(manualSender.waitForExistence(timeout: 5))

        if let sender {
            replaceText(in: manualSender, with: sender)
        }
        if let body {
            replaceText(in: manualBody, with: body)
        }

        let submitButton = app.buttons["manual-import-submit"]
        XCTAssertTrue(waitForHittable(submitButton, timeout: 5))
        submitButton.tap()

        let importAlert = app.alerts["Import result"]
        XCTAssertTrue(importAlert.waitForExistence(timeout: 15))
        importAlert.buttons["Done"].tap()
        XCTAssertTrue(manualBody.waitForNonExistence(timeout: 15))
    }

    @MainActor
    private func replaceText(in element: XCUIElement, with text: String) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()
        if let current = element.value as? String, !current.isEmpty {
            let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count)
            element.typeText(deleteString)
        }
        element.typeText(text)
    }

    @MainActor
    private func confirmFirstNeedsReviewAlert(in app: XCUIApplication) {
        let reviewRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Needs review")
        ).firstMatch
        XCTAssertTrue(reviewRow.waitForExistence(timeout: 15))
        XCTAssertTrue(waitForHittable(reviewRow, timeout: 10))
        reviewRow.tap()

        XCTAssertTrue(app.navigationBars["Review transaction"].waitForExistence(timeout: 10))
        for identifier in [
            "review-quick-amount-0",
            "review-quick-direction-0",
            "review-quick-account-0",
        ] {
            let chip = app.buttons[identifier]
            XCTAssertTrue(
                scrollToHittable(chip, in: app, maximumSwipes: 6),
                "Expected quick-choice chip \(identifier) to be hittable"
            )
            chip.tap()
        }

        let confirmButton = app.buttons["review-confirm-transaction"]
        XCTAssertTrue(scrollToHittable(confirmButton, in: app, maximumSwipes: 6))
        XCTAssertTrue(confirmButton.isEnabled)
        confirmButton.tap()

        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 10))
        XCTAssertTrue(reviewRow.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func completeOnboarding(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Your finances stay yours"].waitForExistence(timeout: 10))
        let continueButton = app.buttons["onboarding-continue"]
        XCTAssertTrue(waitForHittable(continueButton, timeout: 5))
        continueButton.tap()

        XCTAssertTrue(app.staticTexts["Understand alerts locally"].waitForExistence(timeout: 8))
        XCTAssertTrue(waitForHittable(continueButton, timeout: 5))
        continueButton.tap()

        XCTAssertTrue(app.staticTexts["Choose your primary currency"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.pickers["primary-currency-picker"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitForHittable(continueButton, timeout: 5))
        continueButton.tap()

        XCTAssertTrue(app.staticTexts["Connect with Shortcuts"].waitForExistence(timeout: 8))
        let finishButton = app.buttons["onboarding-finish"]
        XCTAssertTrue(waitForHittable(finishButton, timeout: 5))
        finishButton.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 15))
    }

    @MainActor
    private func launchResetApp(
        completedOnboarding: Bool = false,
        confirmedCurrency: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing-reset",
            "--ui-testing-extractor-unavailable",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        if completedOnboarding {
            app.launchArguments += ["-onboarding.completed.v1", "YES"]
        }
        if let confirmedCurrency {
            app.launchArguments += [
                "-primaryCurrencyConfirmed", "YES",
                "-primaryCurrencyCode", confirmedCurrency,
            ]
        }
        app.launch()
        return app
    }

    @MainActor
    private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    @MainActor
    private func isElementCenterInViewport(
        _ element: XCUIElement,
        in app: XCUIApplication
    ) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard !frame.isEmpty, frame.width > 0, frame.height > 0 else { return false }
        let windowFrame = app.windows.firstMatch.frame
        let bounds = windowFrame.isEmpty ? app.frame : windowFrame
        guard !bounds.isEmpty else { return false }
        let safeTop = bounds.minY + 110
        let safeBottom = bounds.maxY - 85
        return frame.midY >= safeTop
            && frame.midY <= safeBottom
            && frame.midX >= bounds.minX
            && frame.midX <= bounds.maxX
    }

    @MainActor
    private func scrollToHittable(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maximumSwipes: Int = 8
    ) -> Bool {
        if isElementCenterInViewport(element, in: app) && waitForHittable(element, timeout: 2.0) {
            return true
        }
        let viewportHeight = app.frame.height
        for _ in 0..<maximumSwipes {
            if element.exists && element.frame.height > 0 && element.frame.midY < viewportHeight * 0.25 {
                scrollContent(in: app, downward: false)
            } else {
                scrollContent(in: app, downward: true)
            }
            if isElementCenterInViewport(element, in: app) && waitForHittable(element, timeout: 2.5) {
                return true
            }
        }
        return isElementCenterInViewport(element, in: app) && waitForHittable(element, timeout: 2.0)
    }

    @MainActor
    private func scrollContent(in app: XCUIApplication, downward: Bool) {
        let start = app.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: downward ? 0.72 : 0.36)
        )
        let end = app.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: downward ? 0.36 : 0.72)
        )
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @MainActor
    private func reveal(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maximumSwipes: Int = 6
    ) -> Bool {
        if element.waitForExistence(timeout: 1) {
            return true
        }

        for _ in 0..<maximumSwipes {
            app.swipeUp()
            if element.waitForExistence(timeout: 1) {
                return true
            }
        }

        return false
    }
}
