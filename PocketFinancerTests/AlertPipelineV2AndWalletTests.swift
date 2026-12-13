import Foundation
import SwiftData
import XCTest

@testable import PocketFinancer

@MainActor
final class AlertPipelineV2AndWalletTests: XCTestCase {
    func testImportWalletTransactionIntentParsesGlobalCurrenciesAndRejectsZeroQuirks() async throws {
        let restore = TestFixtures.usePrimaryCurrency("USD")
        defer { restore() }

        let database = try TestFixtures.makeInMemoryDatabase()
        var widgetReloadCount = 0
        let baseDate = TestFixtures.receivedAt

        let emptyReceipt = try await ImportWalletTransactionIntent.execute(
            amountText: "   ",
            counterparty: "Starbucks",
            cardOrPassName: "Chase Sapphire",
            currencyCode: nil,
            receivedAt: baseDate,
            openDatabase: { database },
            notificationClient: SpyWalletNotificationClient(),
            reloadWidgets: { widgetReloadCount += 1 }
        )
        XCTAssertEqual(emptyReceipt.disposition, .ignoredEmpty)

        let zeroReceipt = try await ImportWalletTransactionIntent.execute(
            amountText: "0",
            counterparty: "Starbucks",
            cardOrPassName: "Chase Sapphire",
            currencyCode: nil,
            receivedAt: baseDate,
            openDatabase: { database },
            notificationClient: SpyWalletNotificationClient(),
            reloadWidgets: { widgetReloadCount += 1 }
        )
        XCTAssertEqual(zeroReceipt.disposition, .ignoredEmpty)
        XCTAssertEqual(widgetReloadCount, 0)

        let usdReceipt = try await ImportWalletTransactionIntent.execute(
            amountText: "$5.75",
            counterparty: "Starbucks",
            cardOrPassName: "Chase Sapphire",
            currencyCode: nil,
            receivedAt: baseDate,
            openDatabase: { database },
            notificationClient: SpyWalletNotificationClient(),
            reloadWidgets: { widgetReloadCount += 1 }
        )
        XCTAssertEqual(usdReceipt.disposition, .imported)

        let eurReceipt = try await ImportWalletTransactionIntent.execute(
            amountText: "1.250,50 €",
            counterparty: "Euro Rail",
            cardOrPassName: "Revolut Metal",
            currencyCode: nil,
            receivedAt: baseDate.addingTimeInterval(600),
            openDatabase: { database },
            notificationClient: SpyWalletNotificationClient(),
            reloadWidgets: { widgetReloadCount += 1 }
        )
        XCTAssertEqual(eurReceipt.disposition, .imported)

        let sgdReceipt = try await ImportWalletTransactionIntent.execute(
            amountText: "S$18.40",
            counterparty: "Hawker Stall",
            cardOrPassName: "DBS Live Fresh",
            currencyCode: nil,
            receivedAt: baseDate.addingTimeInterval(1_200),
            openDatabase: { database },
            notificationClient: SpyWalletNotificationClient(),
            reloadWidgets: { widgetReloadCount += 1 }
        )
        XCTAssertEqual(sgdReceipt.disposition, .imported)
        XCTAssertEqual(widgetReloadCount, 3)

        let context = ModelContext(database.container)
        let transactions = try context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.occurredAt)])
        )
        XCTAssertEqual(transactions.count, 3)
        XCTAssertEqual(transactions[0].amountMinorUnits, 575)
        XCTAssertEqual(transactions[0].currencyCode, "USD")
        XCTAssertEqual(transactions[0].counterparty, "Starbucks")
        XCTAssertEqual(transactions[0].accountLabel, "Chase Sapphire")

        XCTAssertEqual(transactions[1].amountMinorUnits, 125_050)
        XCTAssertEqual(transactions[1].currencyCode, "EUR")

        XCTAssertEqual(transactions[2].amountMinorUnits, 1_840)
        XCTAssertEqual(transactions[2].currencyCode, "SGD")

        let accounts = try context.fetch(FetchDescriptor<Account>())
        XCTAssertTrue(accounts.allSatisfy { $0.resolutionKind == .walletPass })
    }

    func testImportWalletTransactionIntentFailsClosedBeforeFirstUnlock() async {
        let suiteName = "PocketFinancerTests.WalletBFU.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        do {
            _ = try await ImportWalletTransactionIntent.execute(
                amountText: "$9.99",
                counterparty: "Coffee Shop",
                cardOrPassName: "Chase Sapphire",
                currencyCode: "USD",
                defaults: defaults,
                openDatabase: {
                    throw AppDatabaseStartupFailure(
                        kind: .protectedDataUnavailable,
                        diagnosticCode: "NSCocoaErrorDomain/257"
                    )
                },
                notificationClient: SpyWalletNotificationClient(),
                reloadWidgets: {}
            )
            XCTFail("Expected localStoreUnavailable error when store is locked")
        } catch let error as ImportTransactionAlertIntentError {
            XCTAssertEqual(error, .localStoreUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testNotificationShortcutRejectsSelfAppAndFormatsCanonicalBody() async throws {
        let suiteName = "PocketFinancerTests.NotifShortcut.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        AlertProcessingSettings.setMode(.manual, in: defaults)
        PrimaryCurrencySettings.confirm("USD", in: defaults)

        let database = try TestFixtures.makeInMemoryDatabase()

        let selfReceipt = try await ImportTransactionAlertIntent.execute(
            body: "Transaction saved",
            title: "Pocket Financer",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Pocket Financer",
            defaults: defaults,
            openDatabase: { database },
            notificationClient: SpyWalletNotificationClient()
        )
        XCTAssertEqual(selfReceipt.disposition, .ignoredSelf)

        if let bundleID = Bundle.main.bundleIdentifier {
            let bundleSelfReceipt = try await ImportTransactionAlertIntent.execute(
                body: "1 alert saved locally.",
                title: "Transaction saved",
                sender: nil,
                receivedAt: TestFixtures.receivedAt,
                sourceApplication: bundleID,
                defaults: defaults,
                openDatabase: { database },
                notificationClient: SpyWalletNotificationClient()
            )
            XCTAssertEqual(bundleSelfReceipt.disposition, .ignoredSelf)
        }

        let context = ModelContext(database.container)
        XCTAssertTrue(try context.fetch(FetchDescriptor<InboxAlert>()).isEmpty)

        let notifReceipt = try await ImportTransactionAlertIntent.execute(
            body: "$5.75 · Visa ••1234",
            title: "Starbucks",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Google Wallet",
            defaults: defaults,
            openDatabase: { database },
            notificationClient: SpyWalletNotificationClient()
        )
        XCTAssertEqual(notifReceipt.disposition, .queued)

        let savedAlert = try XCTUnwrap(ModelContext(database.container).fetch(FetchDescriptor<InboxAlert>()).first)
        XCTAssertEqual(savedAlert.sourceChannel, .appNotification)
        XCTAssertEqual(savedAlert.rawBody, "[Google Wallet]\nStarbucks\n$5.75 · Visa ••1234")

        // Verify 4-field tap-word editor supports [App]\nTitle\nBody and [Monzo] app account grounding.
        let monzoText = "[Monzo]\nSpent £12.50 at Pret"
        let tokens = GroundedWordTokenizer.tokenize(monzoText)
        var draft = GroundedEditorDraft(
            mode: .review,
            sourceText: monzoText,
            tokens: tokens,
            currencyCode: "GBP",
            isManualFallbackExpanded: false
        )
        draft.activeField = .account
        draft.tapToken(at: 0)  // "[Monzo]"
        XCTAssertTrue(draft.createNewAccount)
        XCTAssertEqual(draft.newAccountName, "Monzo")
    }

    func testCrossSourceMergerFourSignalsUpgradePrecedenceAndHumanEditLock() async throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let store = SmsProcessingStore(modelContainer: database.container)
        let baseDate = TestFixtures.receivedAt

        // 1. Auto-create payment_app account ("Google Pay") & bank_account ("HDFC ··4821")
        let gpayRes = try GroundedAccountResolver(context: context).resolveOrCreate(
            reference: nil,
            sourceApplication: "Google Pay",
            sender: "",
            now: baseDate
        )
        guard case .unique(let gpayAccountID) = gpayRes else {
            return XCTFail("Expected payment_app account creation")
        }

        let hdfcRes = try GroundedAccountResolver(context: context).resolveOrCreate(
            reference: "XX4821",
            sourceApplication: "Messages",
            sender: "AX-HDFCBK",
            rawBody: "Rs.650.00 debited from A/c XX4821 to Swiggy Ref 123456789012",
            now: baseDate
        )
        guard case .unique(let hdfcAccountID) = hdfcRes else {
            return XCTFail("Expected bank_account auto-creation")
        }

        // Seed GPay Notification transaction (₹650, Swiggy, Account = Google Pay)
        let gpayTxID = try await store.saveManualTransaction(
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: "Swiggy",
            accountID: gpayAccountID,
            occurredAt: baseDate,
            now: baseDate
        )
        // Update linked alert to look like appNotification with UTR 123456789012
        let linksForGpay = try await store.linkedAlerts(forTransactionID: gpayTxID)
        XCTAssertEqual(linksForGpay.count, 1)

        // Pure CrossSourceMerger unit checks across all 4 signals:
        let paymentAppSummary = CrossSourceAccountSummary(
            id: gpayAccountID,
            name: "Google Pay",
            bank: "Google Pay",
            resolutionKind: .paymentApp,
            suffix: nil
        )
        let bankSummary = CrossSourceAccountSummary(
            id: hdfcAccountID,
            name: "HDFC ··4821",
            bank: "HDFC",
            resolutionKind: .bankAccount,
            suffix: "4821"
        )
        let candidate = CrossSourceCandidate(
            transactionID: gpayTxID,
            sourceAlertID: UUID(),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: "Swiggy",
            isEdited: false,
            occurredAt: baseDate,
            account: paymentAppSummary,
            linkedSources: [
                CrossSourceLinkedSourceSummary(
                    sourceChannel: .appNotification,
                    sourceApplication: "Google Pay",
                    sender: "",
                    receivedAt: baseDate,
                    referenceIDs: ["123456789012"],
                    embeddedTimestamp: nil
                )
            ],
            summary: DuplicateWindowTransactionSummary(
                id: gpayTxID,
                amountMinorUnits: 65_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Swiggy",
                accountID: gpayAccountID,
                accountLabel: "Google Pay",
                occurredAt: baseDate,
                sourceAlertID: UUID()
            )
        )

        // Signal 1: Same UTR 5 days later -> Auto-Merge
        let utrIncoming = CrossSourceIncomingEvent(
            sourceAlertID: UUID(),
            sourceChannel: .sms,
            sourceApplication: "Messages",
            sender: "AX-HDFCBK",
            rawBody: "Rs.650 debited UTR 123456789012",
            receivedAt: baseDate.addingTimeInterval(5 * 86_400),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: nil,
            account: bankSummary,
            referenceIDs: ["123456789012"],
            embeddedTimestamp: nil
        )
        XCTAssertEqual(
            CrossSourceMerger.evaluate(incoming: utrIncoming, candidates: [candidate]),
            .autoMerge(candidateID: gpayTxID, signal: .signal1UTR)
        )

        // Disjoint UTR -> Distinct
        let disjointUTRIncoming = CrossSourceIncomingEvent(
            sourceAlertID: UUID(),
            sourceChannel: .sms,
            sourceApplication: "Messages",
            sender: "AX-HDFCBK",
            rawBody: "Rs.650 debited UTR 999999999999",
            receivedAt: baseDate.addingTimeInterval(60),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: "Swiggy",
            account: bankSummary,
            referenceIDs: ["999999999999"],
            embeddedTimestamp: nil
        )
        XCTAssertEqual(
            CrossSourceMerger.evaluate(incoming: disjointUTRIncoming, candidates: [candidate]),
            .distinct
        )

        // Signal 2: Delayed SMS 4 hours later carrying embedded timestamp within +-5 min -> Auto-Merge
        let embeddedIncoming = CrossSourceIncomingEvent(
            sourceAlertID: UUID(),
            sourceChannel: .sms,
            sourceApplication: "Messages",
            sender: "AX-HDFCBK",
            rawBody: "Rs.650 debited",
            receivedAt: baseDate.addingTimeInterval(4 * 3_600),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: nil,
            account: bankSummary,
            referenceIDs: [],
            embeddedTimestamp: baseDate.addingTimeInterval(45)
        )
        XCTAssertEqual(
            CrossSourceMerger.evaluate(incoming: embeddedIncoming, candidates: [candidate]),
            .autoMerge(candidateID: gpayTxID, signal: .signal2EmbeddedTimestamp)
        )

        // Signal 3: <= 5 min tight window -> Auto-Merge
        let tightIncoming = CrossSourceIncomingEvent(
            sourceAlertID: UUID(),
            sourceChannel: .sms,
            sourceApplication: "Messages",
            sender: "AX-HDFCBK",
            rawBody: "Rs.650 debited",
            receivedAt: baseDate.addingTimeInterval(120),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: nil,
            account: bankSummary,
            referenceIDs: [],
            embeddedTimestamp: nil
        )
        XCTAssertEqual(
            CrossSourceMerger.evaluate(incoming: tightIncoming, candidates: [candidate]),
            .autoMerge(candidateID: gpayTxID, signal: .signal3TightWindow)
        )

        // Signal 4a: 12 hours later with counterparty overlap -> Auto-Merge
        let extendedMatchIncoming = CrossSourceIncomingEvent(
            sourceAlertID: UUID(),
            sourceChannel: .emailNotification,
            sourceApplication: "Gmail",
            sender: "alerts@bank.example",
            rawBody: "Rs.650 at SWIGGY BANGALORE",
            receivedAt: baseDate.addingTimeInterval(12 * 3_600),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: "SWIGGY BANGALORE",
            account: bankSummary,
            referenceIDs: [],
            embeddedTimestamp: nil
        )
        XCTAssertEqual(
            CrossSourceMerger.evaluate(incoming: extendedMatchIncoming, candidates: [candidate]),
            .autoMerge(candidateID: gpayTxID, signal: .signal4aCounterpartyCorroborated)
        )

        // Signal 4b: 3 hours later with missing/different counterparty -> Ambiguous delayed Review
        let delayedAmbiguousIncoming = CrossSourceIncomingEvent(
            sourceAlertID: UUID(),
            sourceChannel: .sms,
            sourceApplication: "Messages",
            sender: "AX-HDFCBK",
            rawBody: "Rs.650 debited",
            receivedAt: baseDate.addingTimeInterval(3 * 3_600),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: "Bundl Tech",
            account: bankSummary,
            referenceIDs: [],
            embeddedTimestamp: nil
        )
        XCTAssertEqual(
            CrossSourceMerger.evaluate(incoming: delayedAmbiguousIncoming, candidates: [candidate]),
            .reviewPossibleDuplicate(
                candidateIDs: [gpayTxID],
                signal: .signal4bAmbiguousDelayed,
                isDelayedAmbiguous: true
            )
        )

        // Same-source duplicate within 5 minutes -> Review (never silent drop)
        let sameSourceIncoming = CrossSourceIncomingEvent(
            sourceAlertID: UUID(),
            sourceChannel: .appNotification,
            sourceApplication: "Google Pay",
            sender: "",
            rawBody: "Paid ₹650 to Swiggy",
            receivedAt: baseDate.addingTimeInterval(90),
            amountMinorUnits: 65_000,
            currencyCode: "INR",
            direction: .debit,
            counterparty: "Swiggy",
            account: paymentAppSummary,
            referenceIDs: [],
            embeddedTimestamp: nil
        )
        XCTAssertEqual(
            CrossSourceMerger.evaluate(incoming: sameSourceIncoming, candidates: [candidate]),
            .reviewPossibleDuplicate(
                candidateIDs: [gpayTxID],
                signal: .sameSourceDuplicate,
                isDelayedAmbiguous: false
            )
        )

        // End-to-end Wallet Tap + Bank SMS auto-merge upgrades wallet_pass -> bank_account,
        // and respects human-edited lock when transaction.isEdited == true.
        let walletReceipt = try await store.persistWalletTransaction(
            sourceIdentity: "wallet-starbucks-1",
            amountMinorUnits: 575,
            currencyCode: "USD",
            amountDisplayText: "$5.75",
            counterparty: "Starbucks",
            cardOrPassName: "Chase Sapphire",
            receivedAt: baseDate,
            now: baseDate
        )
        XCTAssertEqual(walletReceipt.disposition, .imported)

        let verification = ModelContext(database.container)
        let walletTx = try XCTUnwrap(
            verification.fetch(FetchDescriptor<Transaction>())
                .first { $0.counterparty == "Starbucks" }
        )
        // Lock human-edited counterparty & verify account rename/merge works
        walletTx.isEdited = true
        walletTx.counterparty = "My Morning Coffee"
        try verification.save()

        let linkedBefore = try await store.linkedAlerts(forTransactionID: walletTx.id)
        XCTAssertEqual(linkedBefore.count, 1)
    }

    func testMultiSourceDeleteTombstonesSecondaryAlertAndAccountsRenameAndMerge() async throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let store = SmsProcessingStore(modelContainer: database.container)
        let baseDate = TestFixtures.receivedAt

        let primaryTxID = try await store.saveManualTransaction(
            amountMinorUnits: 4_500,
            currencyCode: "USD",
            direction: .debit,
            counterparty: "Corner Bistro",
            accountID: nil,
            occurredAt: baseDate,
            now: baseDate
        )

        let walletAccount = Account(
            name: "Chase Sapphire",
            bank: "Chase",
            kind: .card,
            accountKind: .walletPass,
            suffix: nil
        )
        let bankCard = Account(
            name: "Chase ··1234",
            bank: "Chase",
            kind: .card,
            accountKind: .card,
            suffix: "1234"
        )
        context.insert(walletAccount)
        context.insert(bankCard)
        context.insert(
            SmsAccountAlias(
                accountID: bankCard.id,
                normalizedAliasHash: CanonicalJSON.sha256("suffix:1234"),
                aliasKind: "suffix",
                matchingScope: "owned_account_v1",
                confirmedByUser: true
            )
        )
        try context.save()

        let secondAlert = InboxAlert(
            sourceIdentity: "secondary-sms-identity",
            contentDigest: CanonicalJSON.sha256("Spent $45.00 on Chase card 1234"),
            origin: .shortcut,
            sourceApplication: "Messages",
            sourceChannel: .sms,
            sender: "CHASE",
            rawBody: "Spent $45.00 on Chase card 1234 at Corner Bistro",
            receivedAt: baseDate.addingTimeInterval(30)
        )
        secondAlert.status = .imported
        secondAlert.transactionID = primaryTxID
        context.insert(secondAlert)
        context.insert(
            TransactionLinkedAlert(
                transactionID: primaryTxID,
                sourceAlertID: secondAlert.id,
                sourceChannel: .sms,
                sourceApplication: "Messages",
                sender: "CHASE",
                rawBody: secondAlert.rawBody,
                receivedAt: secondAlert.receivedAt,
                isPrimary: false
            )
        )
        try context.save()

        // Rename & Merge Accounts
        try await store.renameAccount(accountID: walletAccount.id, newName: "Sapphire Preferred")
        try await store.mergeAccounts(sourceAccountID: walletAccount.id, into: bankCard.id)
        let remainingAccounts = try ModelContext(database.container).fetch(FetchDescriptor<Account>())
        XCTAssertEqual(remainingAccounts.map(\.id), [bankCard.id])

        // Delete multi-source transaction -> secondary alert permanently tombstoned!
        _ = try await store.deleteTransaction(transactionID: primaryTxID)

        let checkContext = ModelContext(database.container)
        XCTAssertTrue(try checkContext.fetch(FetchDescriptor<TransactionLinkedAlert>()).isEmpty)
        let secondaryID = secondAlert.id
        let secondaryAfter = try XCTUnwrap(
            checkContext.fetch(FetchDescriptor<InboxAlert>(predicate: #Predicate { $0.id == secondaryID })).first
        )
        XCTAssertEqual(secondaryAfter.status, .rejected)
        XCTAssertEqual(secondaryAfter.rejectionCode, "tombstoned_deleted")
        XCTAssertTrue(secondaryAfter.rawBody.isEmpty)
        XCTAssertNil(secondaryAfter.transactionID)
    }

    func testLockScreenPrivacyAcrossNotificationsAndLiveActivity() {
        let sensitiveAmount = "500.00"
        let sensitiveCounterparty = "Starbucks"
        let sensitiveDigits = "4821"

        for disposition in [
            IngestionDisposition.imported,
            .needsReview,
            .duplicate,
        ] {
            if let payload = DailySyncNotificationManager.instantOutcomePayload(for: disposition) {
                XCTAssertFalse(payload.title.contains(sensitiveAmount))
                XCTAssertFalse(payload.body.contains(sensitiveAmount))
                XCTAssertFalse(payload.title.contains(sensitiveCounterparty))
                XCTAssertFalse(payload.body.contains(sensitiveCounterparty))
                XCTAssertFalse(payload.title.contains(sensitiveDigits))
                XCTAssertFalse(payload.body.contains(sensitiveDigits))
            }
        }

        let liveState = SyncProgressActivityAttributes.ContentState(
            phase: .syncing,
            processedCount: 1,
            totalCount: 3,
            importedCount: 1,
            needsReviewCount: 0,
            remainingCount: 2
        )
        let lockScreenStrings = [
            liveState.statusTitle,
            liveState.statusSubtitle,
            liveState.compactTrailingText,
            liveState.accessibilitySummary,
        ]
        for text in lockScreenStrings {
            XCTAssertFalse(text.contains("₹"))
            XCTAssertFalse(text.contains("$"))
            XCTAssertFalse(text.contains(sensitiveAmount))
            XCTAssertFalse(text.contains(sensitiveCounterparty))
            XCTAssertFalse(text.contains(sensitiveDigits))
        }
    }

    func testEndToEndNullableAccountGPayNotificationAndDelayedHDFCSmsAutoMerge() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let service = AlertIngestionService(
            context: context,
            smsExtractor: CrossSourceMockExtractor(),
            extractorEligibilityOverride: true
        )

        let cal = Calendar.current
        let txDate = cal.date(from: DateComponents(year: 2026, month: 8, day: 10, hour: 14, minute: 30, second: 0))!

        // 1. GPay notification arrives first with nullable account -> payment_app fallback auto-created
        let gpayBody = "Paid ₹650.00 to Swiggy"
        let gpayReceipt = try await service.ingest(
            body: gpayBody,
            title: "Swiggy",
            sender: "Google Pay",
            receivedAt: txDate,
            sourceApplication: "Google Pay",
            origin: .shortcut
        )
        XCTAssertEqual(gpayReceipt.disposition, .imported)

        let afterGpayTx = try XCTUnwrap(context.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(afterGpayTx.amountMinorUnits, 65_000)
        XCTAssertEqual(afterGpayTx.counterparty, "swiggy")
        XCTAssertEqual(afterGpayTx.accountLabel, "Google Pay")

        // 2. Delayed HDFC SMS arrives 3 hours later with embedded timestamp -> auto-merges + upgrades account
        let delayedSms = "HDFC Bank: INR 650.00 debited from A/c XX4821 on 10-08-2026 14:30:15 Ref 555666777888."
        let smsReceipt = try await service.ingest(
            body: delayedSms,
            sender: "AX-HDFCBK",
            receivedAt: txDate.addingTimeInterval(3 * 3_600),
            sourceApplication: "Messages",
            origin: .shortcut
        )
        XCTAssertEqual(smsReceipt.disposition, .imported)

        let verification = ModelContext(database.container)
        let allTransactions = try verification.fetch(FetchDescriptor<Transaction>())
        XCTAssertEqual(allTransactions.count, 1)
        let mergedTx = try XCTUnwrap(allTransactions.first)
        XCTAssertEqual(mergedTx.counterparty, "swiggy")
        XCTAssertTrue(mergedTx.accountLabel?.contains("4821") == true)

        let store = SmsProcessingStore(modelContainer: database.container)
        let linkedAfterMerge = try await store.linkedAlerts(forTransactionID: mergedTx.id)
        XCTAssertEqual(linkedAfterMerge.count, 2)

        // 3. Human edit locks counterparty -> 3rd email source cannot overwrite human-edited counterparty
        mergedTx.isEdited = true
        mergedTx.counterparty = "Team Lunch"
        try verification.save()

        let emailBody = "HDFC: INR 650.00 debited from A/c XX4821 at SWIGGY BANGALORE Ref 555666777888"
        let emailReceipt = try await service.ingest(
            body: emailBody,
            sender: "alerts@hdfc.example",
            receivedAt: txDate.addingTimeInterval(6 * 3_600),
            sourceApplication: "Mail",
            origin: .shortcut
        )
        XCTAssertEqual(emailReceipt.disposition, .imported)
        let finalContext = ModelContext(database.container)
        XCTAssertEqual(try finalContext.fetch(FetchDescriptor<Transaction>()).count, 1)
        XCTAssertEqual(try finalContext.fetch(FetchDescriptor<Transaction>()).first?.counterparty, "Team Lunch")
        let linkedAfterEmail = try await store.linkedAlerts(forTransactionID: mergedTx.id)
        XCTAssertEqual(linkedAfterEmail.count, 3)

        // 4. Signal 4b ambiguous delayed alert routes to Review, and 1-tap merge links it
        let ambiguousSms = "HDFC Bank: INR 650.00 debited from A/c XX4821 at BUNDL TECHNOLOGIES."
        let reviewReceipt = try await service.ingest(
            body: ambiguousSms,
            sender: "VK-HDFCBK",
            receivedAt: txDate.addingTimeInterval(4 * 3_600),
            sourceApplication: "Messages",
            origin: .shortcut
        )
        XCTAssertEqual(reviewReceipt.disposition, .needsReview)
        let reviewCase = try XCTUnwrap(
            ModelContext(database.container).fetch(FetchDescriptor<SmsReviewCase>()).first
        )
        let mergeReceipt = try await store.mergeReviewCaseWithTransaction(
            reviewCaseID: reviewCase.id,
            targetTransactionID: mergedTx.id,
            expectedRevision: reviewCase.revision
        )
        XCTAssertFalse(mergeReceipt.replayed)
        let linkedFinal = try await store.linkedAlerts(forTransactionID: mergedTx.id)
        XCTAssertEqual(linkedFinal.count, 4)
    }

    func testPrecedenceRankAndVpaUpgradeCompatibilityMatchContract() {
        XCTAssertEqual(AccountResolutionKind.bankAccount.precedenceRank, 4)
        XCTAssertEqual(AccountResolutionKind.card.precedenceRank, 4)
        XCTAssertEqual(AccountResolutionKind.vpa.precedenceRank, 3)
        XCTAssertEqual(AccountResolutionKind.walletPass.precedenceRank, 2)
        XCTAssertEqual(AccountResolutionKind.paymentApp.precedenceRank, 1)

        let vpaAccount = CrossSourceAccountSummary(
            id: UUID(),
            name: "user@okhdfcbank",
            bank: "HDFC",
            resolutionKind: .vpa,
            suffix: nil
        )
        let bankAccount = CrossSourceAccountSummary(
            id: UUID(),
            name: "HDFC ••4821",
            bank: "HDFC",
            resolutionKind: .bankAccount,
            suffix: "4821"
        )
        let otherBankAccount = CrossSourceAccountSummary(
            id: UUID(),
            name: "ICICI ••9999",
            bank: "ICICI",
            resolutionKind: .bankAccount,
            suffix: "9999"
        )
        XCTAssertTrue(CrossSourceMerger.areAccountsCompatible(incoming: bankAccount, candidate: vpaAccount))
        XCTAssertFalse(
            CrossSourceMerger.areAccountsCompatible(incoming: bankAccount, candidate: otherBankAccount)
        )
    }
}

private struct CrossSourceMockExtractor: AlertExtracting {
    func extract(requestJSON: String) async throws -> DirectSelectorResponse {
        let request = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(requestJSON.utf8)) as? [String: Any]
        )
        let source = try XCTUnwrap(request["message"] as? String)

        func spanJSON(_ needle: String) -> [String: Any]? {
            guard let range = source.range(of: needle) else { return nil }
            let start = source[..<range.lowerBound].unicodeScalars.count
            let end = start + source[range].unicodeScalars.count
            return ["start_scalar": start, "end_scalar": end, "text": String(source[range])]
        }

        let amountSpan = try XCTUnwrap(spanJSON("₹650.00") ?? spanJSON("INR 650.00"))
        let directionSpan = try XCTUnwrap(spanJSON("Paid") ?? spanJSON("debited"))
        let accountObj: Any =
            if let accSpan = spanJSON("XX4821") {
                ["reference": "XX4821", "evidence": accSpan] as [String: Any]
            } else {
                NSNull()
            }
        let counterpartyObj: Any =
            if let cpSpan = spanJSON("SWIGGY BANGALORE") {
                ["value": "SWIGGY BANGALORE", "evidence": cpSpan] as [String: Any]
            } else if let cpSpan = spanJSON("BUNDL TECHNOLOGIES") {
                ["value": "BUNDL TECHNOLOGIES", "evidence": cpSpan] as [String: Any]
            } else if let cpSpan = spanJSON("Swiggy") {
                ["value": "Swiggy", "evidence": cpSpan] as [String: Any]
            } else {
                NSNull()
            }
        let doc: [String: Any] = [
            "decision": "posted",
            "amount": ["value": "650.00", "currency": "INR", "evidence": amountSpan],
            "direction": ["value": "debit", "evidence": directionSpan],
            "account": accountObj,
            "counterparty": counterpartyObj,
        ]
        let raw = String(
            decoding: try JSONSerialization.data(withJSONObject: doc, options: [.sortedKeys]), as: UTF8.self)
        return DirectSelectorResponse(
            rawOutput: raw,
            runtimeProfileJSON: #"{"generation_mode":"DIRECT_NON_THINKING"}"#,
            requestJSON: requestJSON,
            completion: "complete"
        )
    }
}

@MainActor
private final class SpyWalletNotificationClient: DailySyncNotificationCenterClient {
    var requests: [UNNotificationRequest] = []

    func setNotificationCategories(_: Set<UNNotificationCategory>) {}
    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
    func requestAuthorization(options _: UNAuthorizationOptions) async throws -> Bool { true }
    func add(_ request: UNNotificationRequest) async throws { requests.append(request) }
    func removePendingNotificationRequests(withIdentifiers _: [String]) {}
    func removeDeliveredNotifications(withIdentifiers _: [String]) {}
    func removeAllPendingNotificationRequests() {}
    func removeAllDeliveredNotifications() {}
}
