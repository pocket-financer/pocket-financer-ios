import XCTest

final class StillCentUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testOnboardingReachesDirectReviewProcessingDetailsAndConfirmation() throws {
        let app = launchResetApp(seedReviewAlert: true)
        completeOnboarding(in: app)

        let summaryCard = app.descendants(matching: .any)["monthly-summary"]
        XCTAssertTrue(summaryCard.waitForExistence(timeout: 6) || app.buttons["Out"].waitForExistence(timeout: 4))

        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 10))
        transactionsTab.tap()
        XCTAssertTrue(waitForTransactionsScreen(in: app))

        let reviewRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Needs review")
        ).firstMatch
        XCTAssertTrue(waitForHittable(reviewRow, timeout: 10))
        reviewRow.tap()

        // Direct navigation to Unified 4-Field Grounded Editor in Review mode
        XCTAssertTrue(app.descendants(matching: .any)["review-source-evidence"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["review-field-switch-amount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["review-field-switch-direction"].exists)
        XCTAssertTrue(app.buttons["review-field-switch-account"].exists)
        XCTAssertTrue(app.buttons["review-field-switch-merchant"].exists)

        // Verify "Processing details" link leads to "Processing Details"
        let processingLink = app.buttons["open-processing-details"]
        XCTAssertTrue(waitForHittable(processingLink, timeout: 5))
        processingLink.tap()

        XCTAssertTrue(app.navigationBars["Processing Details"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["review-outcome"].waitForExistence(timeout: 5))

        let backButton = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(waitForHittable(backButton, timeout: 5))
        backButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["review-source-evidence"].waitForExistence(timeout: 10))

        // Assign required fields via tap-word chips from the sample alert
        assignWordChip(in: app, fieldSwitchID: "review-field-switch-amount", tokenText: "Rs.500.00")
        assignWordChip(in: app, fieldSwitchID: "review-field-switch-direction", tokenText: "debited")
        assignWordChip(in: app, fieldSwitchID: "review-field-switch-account", tokenText: "XXXXXX0000")

        let confirmButton = app.buttons["review-confirm-transaction"]
        XCTAssertTrue(scrollToHittable(confirmButton, in: app, maximumSwipes: 6))
        XCTAssertTrue(confirmButton.isEnabled)
        confirmButton.tap()

        XCTAssertTrue(waitForTransactionsScreen(in: app))
        XCTAssertTrue(reviewRow.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testDirectReviewRejectRemovesAlertFromNeedsReview() throws {
        let app = launchResetApp(
            completedOnboarding: true,
            confirmedCurrency: "INR",
            seedReviewAlert: true
        )
        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 15))
        transactionsTab.tap()
        XCTAssertTrue(waitForTransactionsScreen(in: app))

        let reviewRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Needs review")
        ).firstMatch
        XCTAssertTrue(waitForHittable(reviewRow, timeout: 10))
        reviewRow.tap()

        XCTAssertTrue(app.descendants(matching: .any)["review-source-evidence"].waitForExistence(timeout: 10))
        let rejectButton = app.buttons["review-reject-alert"]
        XCTAssertTrue(scrollToHittable(rejectButton, in: app, maximumSwipes: 8))
        rejectButton.tap()

        XCTAssertTrue(waitForTransactionsScreen(in: app))
        XCTAssertTrue(reviewRow.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAccountFilterMenuShowsPillFiltersTransactionsAndClears() throws {
        let app = launchResetApp(
            completedOnboarding: true,
            confirmedCurrency: "INR",
            seedTwoReviewAlerts: true
        )
        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 15))
        transactionsTab.tap()
        XCTAssertTrue(waitForTransactionsScreen(in: app))

        // First account + transaction (HDFC a/c XXXXXX0000 at Demo Store)
        confirmFirstNeedsReviewAlert(
            in: app,
            amountToken: "Rs.500.00",
            directionToken: "debited",
            accountToken: "XXXXXX0000",
            expectAllReviewRowsCleared: false
        )

        // Second account + transaction (ICICI card XX4321 at Coffee House)
        confirmFirstNeedsReviewAlert(
            in: app,
            amountToken: "Rs.250.00",
            directionToken: "debited",
            accountToken: "XX4321",
            expectAllReviewRowsCleared: true
        )

        // Tap the account filter pill for suffix 4321
        let filterStrip = app.scrollViews["timeline-filter-strip"]
        let allAccountsPill = app.buttons["timeline-filter-account-all"]
        let iciciPill = app.buttons.matching(
            NSPredicate(
                format: "identifier BEGINSWITH 'timeline-filter-account-' AND label CONTAINS[c] %@",
                "4321"
            )
        ).firstMatch
        XCTAssertTrue(iciciPill.waitForExistence(timeout: 8))
        for _ in 0..<4 where !iciciPill.isHittable {
            if filterStrip.exists {
                filterStrip.swipeLeft()
            } else {
                allAccountsPill.swipeLeft()
            }
        }
        XCTAssertTrue(waitForHittable(iciciPill, timeout: 8))
        iciciPill.tap()

        // List filters to the 4321 (Rs.250) transaction only
        let iciciRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "250")
        ).firstMatch
        let hdfcRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "500")
        ).firstMatch
        XCTAssertTrue(iciciRow.waitForExistence(timeout: 5))
        XCTAssertTrue(hdfcRow.waitForNonExistence(timeout: 5))

        // Clear the filter via the All Accounts pill
        for _ in 0..<4 where !allAccountsPill.isHittable {
            if filterStrip.exists {
                filterStrip.swipeRight()
            } else {
                iciciPill.swipeRight()
            }
        }
        XCTAssertTrue(waitForHittable(allAccountsPill, timeout: 5))
        allAccountsPill.tap()

        XCTAssertTrue(iciciRow.waitForExistence(timeout: 5))
        XCTAssertTrue(hdfcRow.waitForExistence(timeout: 5))
    }

    @MainActor
    func testTransactionsPullDownKeepsHeaderSearchAndFilterStripOrdered() {
        let app = launchResetApp(completedOnboarding: true, confirmedCurrency: "INR")
        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 10))
        transactionsTab.tap()
        XCTAssertTrue(waitForTransactionsScreen(in: app))

        let navBar = app.navigationBars["Transactions"]
        let searchField = app.searchFields.firstMatch
        let allAccountsPill = app.buttons["timeline-filter-account-all"]
        XCTAssertTrue(navBar.waitForExistence(timeout: 5))
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        XCTAssertTrue(allAccountsPill.waitForExistence(timeout: 5))

        XCTAssertGreaterThanOrEqual(
            allAccountsPill.frame.minY,
            searchField.frame.maxY - 1,
            "Filter strip should appear below the search bar at rest"
        )

        // Pull down on the Transactions scroll view to verify no overlap or chrome inversion.
        scrollContent(in: app, downward: false)

        XCTAssertTrue(navBar.exists)
        XCTAssertTrue(searchField.exists)
        XCTAssertTrue(allAccountsPill.exists)
        XCTAssertGreaterThanOrEqual(
            allAccountsPill.frame.minY,
            searchField.frame.maxY - 1,
            "Filter strip should remain below the search bar after pull-down"
        )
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

        XCTAssertTrue(app.staticTexts["GENERAL"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["settings-appearance-auto"].exists)
        let darkAppearanceButton = app.buttons["settings-appearance-dark"]
        XCTAssertTrue(waitForHittable(darkAppearanceButton, timeout: 5))
        darkAppearanceButton.tap()
        let autoAppearanceButton = app.buttons["settings-appearance-auto"]
        XCTAssertTrue(waitForHittable(autoAppearanceButton, timeout: 5))
        autoAppearanceButton.tap()

        XCTAssertTrue(reveal(app.staticTexts["AUTOMATIONS & SYNC"], in: app))
        let manualModeButton = app.buttons["settings-processing-mode-manual"]
        let dailyModeButton = app.buttons["settings-processing-mode-daily_prompt"]
        let instantModeButton = app.buttons["settings-processing-mode-instant"]
        XCTAssertTrue(scrollToHittable(manualModeButton, in: app))
        XCTAssertTrue(dailyModeButton.exists)
        XCTAssertTrue(instantModeButton.exists)
        XCTAssertFalse(app.datePickers["settings-daily-prompt-time-picker"].exists)

        dailyModeButton.tap()
        dismissSystemNotificationPromptIfPresent()
        XCTAssertTrue(app.datePickers["settings-daily-prompt-time-picker"].waitForExistence(timeout: 5))

        XCTAssertTrue(scrollToHittable(manualModeButton, in: app))
        manualModeButton.tap()
        XCTAssertTrue(app.datePickers["settings-daily-prompt-time-picker"].waitForNonExistence(timeout: 5))

        let eraseButton = app.buttons["erase-all-data"]
        XCTAssertTrue(scrollToHittable(eraseButton, in: app))

        let diagnosticsLink = app.buttons["settings-diagnostics-toggle"]
        XCTAssertTrue(scrollToHittable(diagnosticsLink, in: app))
        diagnosticsLink.tap()

        XCTAssertTrue(app.navigationBars["Diagnostics & Processing"].waitForExistence(timeout: 8))
        let strictToggle = app.switches["settings-strict-span-coordinates"]
        XCTAssertTrue(scrollToHittable(strictToggle, in: app))
        XCTAssertEqual(strictToggle.value as? String, "0")
        let nestedSwitch = strictToggle.switches.firstMatch
        let strictTarget = nestedSwitch.exists ? nestedSwitch : strictToggle
        strictTarget.tap()
        XCTAssertEqual(strictToggle.value as? String, "1")
        strictTarget.tap()
        XCTAssertEqual(strictToggle.value as? String, "0")

        XCTAssertTrue(reveal(app.staticTexts["LOCAL INBOX COUNTERS"], in: app))
        XCTAssertTrue(reveal(app.buttons["retry-saved-alerts"], in: app))
    }

    @MainActor
    func testAutomationSetupSplitsIOS26AndIOS27Capabilities() throws {
        let app26 = launchResetApp(
            completedOnboarding: true,
            confirmedCurrency: "INR",
            iosMajorVersionOverride: 26
        )
        openAutomationSetup(in: app26)

        XCTAssertTrue(app26.descendants(matching: .any)["automation-connection-banner"].waitForExistence(timeout: 5))
        XCTAssertTrue(reveal(app26.descendants(matching: .any)["shortcut-template-card-apple-pay"], in: app26))
        XCTAssertTrue(app26.buttons["shortcut-install-button-apple-pay"].exists)
        XCTAssertTrue(reveal(app26.descendants(matching: .any)["shortcut-template-card-bank-sms"], in: app26))
        XCTAssertTrue(app26.buttons["shortcut-install-button-bank-sms"].exists)
        XCTAssertTrue(reveal(app26.descendants(matching: .any)["shortcut-template-card-app-notifications"], in: app26))
        XCTAssertTrue(reveal(app26.staticTexts["shortcut-ios27-badge"], in: app26))
        XCTAssertFalse(app26.buttons["shortcut-install-button-app-notifications"].exists)
        app26.terminate()

        let app27 = launchResetApp(
            completedOnboarding: true,
            confirmedCurrency: "INR",
            iosMajorVersionOverride: 27
        )
        openAutomationSetup(in: app27)

        XCTAssertTrue(app27.descendants(matching: .any)["automation-connection-banner"].waitForExistence(timeout: 5))
        XCTAssertTrue(reveal(app27.descendants(matching: .any)["shortcut-template-card-apple-pay"], in: app27))
        XCTAssertTrue(app27.buttons["shortcut-install-button-apple-pay"].exists)
        XCTAssertTrue(reveal(app27.descendants(matching: .any)["shortcut-template-card-app-notifications"], in: app27))
        XCTAssertTrue(app27.buttons["shortcut-install-button-app-notifications"].exists)
        XCTAssertTrue(reveal(app27.descendants(matching: .any)["shortcut-template-card-bank-sms"], in: app27))
        XCTAssertTrue(app27.buttons["shortcut-install-button-bank-sms-inr"].exists)
        XCTAssertTrue(app27.buttons["shortcut-install-button-bank-sms-rs"].exists)
        XCTAssertTrue(app27.buttons["shortcut-install-button-bank-sms-rupee"].exists)
        XCTAssertFalse(app27.staticTexts["shortcut-ios27-badge"].exists)
    }

    @MainActor
    func testHomeShowsSyncButtonAndPendingAlertStripWithoutAutoDrainingOnLaunch() throws {
        let app = launchResetApp(
            completedOnboarding: true,
            confirmedCurrency: "INR",
            seedPendingAlert: true
        )

        let syncButton = app.buttons["home-sync-button"]
        XCTAssertTrue(syncButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["home-import-alert-button"].exists)

        let pendingStripButton = app.buttons["home-pending-sync-now-button"]
        XCTAssertTrue(pendingStripButton.waitForExistence(timeout: 8))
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
        XCTAssertFalse(app.tabBars.buttons["Home"].exists)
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
    func testManualEntrySheetOpensDirectlyWithoutPasteAlertAndSavesTransaction() throws {
        let app = launchResetApp(completedOnboarding: true, confirmedCurrency: "INR")
        // Verify idle Home hides Sync toolbar button and surfaces Day-1 Get Started card.
        XCTAssertTrue(app.buttons["home-import-alert-button"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home-sync-button"].exists)
        XCTAssertTrue(reveal(app.descendants(matching: .any)["home-get-started-card"], in: app))

        let transactionsTab = app.tabBars.buttons["Transactions"]
        XCTAssertTrue(waitForHittable(transactionsTab, timeout: 15))
        transactionsTab.tap()
        XCTAssertTrue(waitForTransactionsScreen(in: app))

        let importButton = app.buttons["import-alert-button"]
        XCTAssertTrue(waitForHittable(importButton, timeout: 10))
        importButton.tap()

        XCTAssertTrue(app.navigationBars["Add Transaction"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["manual-sheet-mode-paste_alert"].exists)
        XCTAssertFalse(app.textViews["manual-body"].exists)

        let accountLabel = app.staticTexts["ACCOUNT"]
        let accountMenu = app.buttons["manual-quick-account"]
        XCTAssertTrue(accountLabel.waitForExistence(timeout: 5))
        XCTAssertTrue(accountMenu.waitForExistence(timeout: 5))
        XCTAssertTrue(app.datePickers["manual-quick-date"].waitForExistence(timeout: 5))

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "manual-entry-sheet"
        attachment.lifetime = .keepAlways
        add(attachment)

        XCTAssertLessThan(
            abs(accountLabel.frame.midY - accountMenu.frame.midY),
            12,
            "ACCOUNT label and account menu should be vertically aligned on the same row"
        )
        XCTAssertLessThan(
            accountMenu.frame.height,
            44,
            "Account menu label should stay on a single line"
        )

        let saveButton = app.buttons["manual-quick-entry-submit"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        XCTAssertFalse(saveButton.isEnabled, "Save should stay disabled until an amount is entered")

        // Leave counterparty empty to verify it is optional while amount is required.
        let amountField = app.textFields["manual-quick-amount"]
        XCTAssertTrue(waitForHittable(amountField, timeout: 5))
        amountField.tap()
        amountField.typeText("320")

        XCTAssertTrue(waitForHittable(saveButton, timeout: 5))
        XCTAssertTrue(saveButton.isEnabled, "Save should enable once a valid amount is entered")
        saveButton.tap()

        XCTAssertTrue(app.navigationBars["Add Transaction"].waitForNonExistence(timeout: 10))
        let savedRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Manual Entry")
        ).firstMatch
        XCTAssertTrue(waitForHittable(savedRow, timeout: 10))
        savedRow.tap()

        XCTAssertTrue(app.navigationBars["Receipt"].waitForExistence(timeout: 10))
        let editButton = app.buttons["receipt-edit-button"]
        XCTAssertTrue(waitForHittable(editButton, timeout: 10))
        editButton.tap()

        XCTAssertTrue(app.navigationBars["Edit Transaction"].waitForExistence(timeout: 10))
        let fallbackToggle = app.buttons["editor-manual-fallback-toggle"]
        XCTAssertTrue(scrollToHittable(fallbackToggle, in: app, maximumSwipes: 6))
        fallbackToggle.tap()

        let cardSegment = app.buttons["editor-new-account-kind-card"]
        let bankSegment = app.buttons["editor-new-account-kind-account"]
        XCTAssertTrue(scrollToHittable(cardSegment, in: app, maximumSwipes: 6))
        XCTAssertTrue(bankSegment.waitForExistence(timeout: 5))

        let editAttachment = XCTAttachment(screenshot: app.screenshot())
        editAttachment.name = "edit-transaction-account-kind"
        editAttachment.lifetime = .keepAlways
        add(editAttachment)

        XCTAssertGreaterThan(
            cardSegment.frame.width,
            100,
            "Card segment should expand evenly instead of collapsing to its text width"
        )
        XCTAssertLessThan(
            abs(cardSegment.frame.width - bankSegment.frame.width),
            10,
            "Card and Bank Account segments should have equal width"
        )
    }

    @MainActor
    private func confirmFirstNeedsReviewAlert(
        in app: XCUIApplication,
        amountToken: String,
        directionToken: String,
        accountToken: String,
        expectAllReviewRowsCleared: Bool = true
    ) {
        let reviewRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Needs review")
        ).firstMatch
        XCTAssertTrue(reviewRow.waitForExistence(timeout: 15))
        XCTAssertTrue(waitForHittable(reviewRow, timeout: 10))
        reviewRow.tap()

        XCTAssertTrue(app.descendants(matching: .any)["review-source-evidence"].waitForExistence(timeout: 10))
        assignWordChip(in: app, fieldSwitchID: "review-field-switch-amount", tokenText: amountToken)
        assignWordChip(in: app, fieldSwitchID: "review-field-switch-direction", tokenText: directionToken)
        assignWordChip(in: app, fieldSwitchID: "review-field-switch-account", tokenText: accountToken)

        let confirmButton = app.buttons["review-confirm-transaction"]
        XCTAssertTrue(scrollToHittable(confirmButton, in: app, maximumSwipes: 6))
        XCTAssertTrue(confirmButton.isEnabled)
        confirmButton.tap()

        XCTAssertTrue(waitForTransactionsScreen(in: app))
        if expectAllReviewRowsCleared {
            XCTAssertTrue(reviewRow.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    private func assignWordChip(in app: XCUIApplication, fieldSwitchID: String, tokenText: String) {
        let fieldSwitch = app.buttons[fieldSwitchID]
        let rawFieldName = fieldSwitchID.replacingOccurrences(of: "review-field-switch-", with: "")
        let fieldName = rawFieldName == "merchant" ? "counterparty" : rawFieldName
        let editingLabel = app.staticTexts["Editing: \(fieldName)"]

        XCTAssertTrue(waitForHittable(fieldSwitch, timeout: 5))
        fieldSwitch.tap()
        if !editingLabel.waitForExistence(timeout: 3) {
            XCTAssertTrue(waitForHittable(fieldSwitch, timeout: 3))
            fieldSwitch.tap()
            XCTAssertTrue(editingLabel.waitForExistence(timeout: 3))
        }

        let wordChip = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'grounded-word-chip-' AND label == %@", tokenText)
        ).firstMatch
        XCTAssertTrue(scrollToHittable(wordChip, in: app, maximumSwipes: 4))
        wordChip.tap()

        if !waitForFieldAssigned(fieldSwitch, timeout: 5.0) {
            if !editingLabel.exists {
                XCTAssertTrue(waitForHittable(fieldSwitch, timeout: 3))
                fieldSwitch.tap()
                XCTAssertTrue(editingLabel.waitForExistence(timeout: 3))
            }
            XCTAssertTrue(scrollToHittable(wordChip, in: app, maximumSwipes: 4))
            wordChip.tap()
            XCTAssertTrue(
                waitForFieldAssigned(fieldSwitch, timeout: 5.0),
                "Expected \(fieldSwitchID) to update after tapping \(tokenText)"
            )
        }
    }

    @MainActor
    private func waitForFieldAssigned(_ fieldSwitch: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if fieldSwitch.exists && !fieldSwitch.label.localizedCaseInsensitiveContains("Tap") {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return fieldSwitch.exists && !fieldSwitch.label.localizedCaseInsensitiveContains("Tap")
    }

    @MainActor
    private func completeOnboarding(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Your finances stay yours"].waitForExistence(timeout: 10))
        let continueButton = app.buttons["onboarding-continue"]
        XCTAssertTrue(waitForHittable(continueButton, timeout: 5))
        continueButton.tap()

        XCTAssertTrue(app.staticTexts["Smart, completely on-device"].waitForExistence(timeout: 8))
        XCTAssertTrue(waitForHittable(continueButton, timeout: 5))
        continueButton.tap()

        XCTAssertTrue(app.staticTexts["Choose your primary currency"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.pickers["primary-currency-picker"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitForHittable(continueButton, timeout: 5))
        continueButton.tap()

        XCTAssertTrue(app.staticTexts["Turn on automatic capture"].waitForExistence(timeout: 8))
        let finishButton = app.buttons["onboarding-finish"]
        XCTAssertTrue(waitForHittable(finishButton, timeout: 5))
        finishButton.tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 15))
    }

    @MainActor
    private func waitForTransactionsScreen(in app: XCUIApplication) -> Bool {
        if app.navigationBars["Transactions"].waitForExistence(timeout: 10) {
            return true
        }
        return app.descendants(matching: .any)["transactions-header"].waitForExistence(timeout: 2)
    }

    @MainActor
    private func openAutomationSetup(in app: XCUIApplication) {
        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(waitForHittable(settingsTab, timeout: 15))
        settingsTab.tap()

        let automationLink = app.buttons["settings-automation-setup-link"]
        XCTAssertTrue(scrollToHittable(automationLink, in: app, maximumSwipes: 8))
        automationLink.tap()

        XCTAssertTrue(app.navigationBars["Automation Setup"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func launchResetApp(
        completedOnboarding: Bool = false,
        confirmedCurrency: String? = nil,
        seedPendingAlert: Bool = false,
        seedReviewAlert: Bool = false,
        seedTwoReviewAlerts: Bool = false,
        iosMajorVersionOverride: Int? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--ui-testing-reset",
            "--ui-testing-extractor-unavailable",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        if seedPendingAlert {
            app.launchArguments.append("--ui-testing-seed-pending-alert")
        }
        if seedReviewAlert {
            app.launchArguments.append("--ui-testing-seed-review-alert")
        }
        if seedTwoReviewAlerts {
            app.launchArguments.append("--ui-testing-seed-two-review-alerts")
        }
        if completedOnboarding {
            app.launchArguments += ["-onboarding.completed.v1", "YES"]
        }
        if let confirmedCurrency {
            app.launchArguments += [
                "-primaryCurrencyConfirmed", "YES",
                "-primaryCurrencyCode", confirmedCurrency,
            ]
        }
        if let iosMajorVersionOverride {
            app.launchArguments += [
                "--ui-testing-ios-major-version",
                String(iosMajorVersionOverride),
            ]
        }
        app.launch()
        return app
    }

    @MainActor
    private func dismissSystemNotificationPromptIfPresent() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allowButton = springboard.buttons["Allow"]
        if allowButton.waitForExistence(timeout: 2) {
            allowButton.tap()
            return
        }
        let dontAllowButton = springboard.buttons["Don’t Allow"]
        if dontAllowButton.exists {
            dontAllowButton.tap()
        }
    }

    @MainActor
    private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && hasFiniteNonEmptyFrame(element) && element.isHittable {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return element.exists && hasFiniteNonEmptyFrame(element) && element.isHittable
    }

    @MainActor
    private func hasFiniteNonEmptyFrame(_ element: XCUIElement) -> Bool {
        let frame = element.frame
        return !frame.isNull
            && !frame.isEmpty
            && frame.origin.x.isFinite
            && frame.origin.y.isFinite
            && frame.width.isFinite
            && frame.height.isFinite
            && frame.width > 0
            && frame.height > 0
    }

    @MainActor
    private func isElementCenterInViewport(
        _ element: XCUIElement,
        in app: XCUIApplication
    ) -> Bool {
        guard element.exists, hasFiniteNonEmptyFrame(element) else { return false }
        let frame = element.frame
        let window = app.windows.firstMatch
        let bounds = window.exists && hasFiniteNonEmptyFrame(window) ? window.frame : app.frame
        guard
            !bounds.isNull,
            !bounds.isEmpty,
            bounds.origin.x.isFinite,
            bounds.origin.y.isFinite,
            bounds.width > 0,
            bounds.height > 0
        else { return false }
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
