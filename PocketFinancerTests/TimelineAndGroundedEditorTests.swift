import Foundation
import SwiftData
import XCTest

@testable import PocketFinancer

@MainActor
final class TimelineAndGroundedEditorTests: XCTestCase {
    private var fixedCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    func testTimelineOrdersDaysAndIntraDayEntriesMonotonicallyNewestFirst() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 19)))
        let tMorning = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 8, minute: 51))
        )
        let tEvening = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 18, minute: 42))
        )
        let yesterday = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 14, minute: 10))
        )

        let entries = [
            TimelineLedgerEntry(
                id: UUID(),
                amountMinorUnits: 41_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Morning Ride",
                accountID: nil,
                accountLabel: "ICICI ··9012",
                occurredAt: tMorning,
                calendar: calendar
            ),
            TimelineLedgerEntry(
                id: UUID(),
                amountMinorUnits: 120_000,
                currencyCode: "USD",
                direction: .credit,
                merchant: "USD Refund",
                accountID: nil,
                accountLabel: "US ··1001",
                occurredAt: yesterday,
                calendar: calendar
            ),
            TimelineLedgerEntry(
                id: UUID(),
                amountMinorUnits: 64_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Evening Coffee",
                accountID: nil,
                accountLabel: "HDFC ··4821",
                occurredAt: tEvening,
                calendar: calendar
            ),
        ]

        let sections = TimelineLedgerBuilder.filterAndGroup(
            entries: entries,
            directionFilter: .all,
            accountFilter: .all,
            searchText: "",
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(sections.count, 2)
        XCTAssertEqual(sections[0].dayKey, HeatmapDayKey(year: 2026, month: 12, day: 4))
        XCTAssertEqual(sections[0].entries.map(\.merchant), ["Evening Coffee", "Morning Ride"])
        XCTAssertEqual(sections[0].entries.map(\.timeText), ["18:42", "08:51"])
        XCTAssertEqual(sections[1].dayKey, HeatmapDayKey(year: 2026, month: 12, day: 3))
        XCTAssertEqual(sections[1].currencyTotals.map(\.currencyCode), ["USD"])
        XCTAssertEqual(sections[1].currencyTotals.first?.inflowMinorUnits, 120_000)
    }

    func testTimelineFiltersByDirectionAccountAndSearchTextSafely() throws {
        let calendar = fixedCalendar
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12)))
        let hdfcID = UUID()
        let iciciID = UUID()

        let entries = [
            TimelineLedgerEntry(
                id: UUID(),
                amountMinorUnits: 64_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Blue Tokai",
                accountID: hdfcID,
                accountLabel: "HDFC ··4821",
                occurredAt: today,
                calendar: calendar
            ),
            TimelineLedgerEntry(
                id: UUID(),
                amountMinorUnits: 32_000,
                currencyCode: "INR",
                direction: .credit,
                merchant: "Swiggy Refund",
                accountID: hdfcID,
                accountLabel: "HDFC ··4821",
                occurredAt: today,
                calendar: calendar
            ),
            TimelineLedgerEntry(
                id: UUID(),
                amountMinorUnits: 129_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Blinkit",
                accountID: iciciID,
                accountLabel: "ICICI ··9012",
                occurredAt: today,
                calendar: calendar
            ),
            TimelineLedgerEntry(
                id: UUID(),
                amountMinorUnits: 15_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Metro Cash",
                accountID: nil,
                accountLabel: nil,
                occurredAt: today,
                calendar: calendar
            ),
        ]

        let onlyCredits = TimelineLedgerBuilder.filterAndGroup(
            entries: entries,
            directionFilter: .inflow,
            accountFilter: .all,
            searchText: "",
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )
        XCTAssertEqual(onlyCredits.flatMap(\.entries).map(\.merchant), ["Swiggy Refund"])

        let onlyUnassigned = TimelineLedgerBuilder.filterAndGroup(
            entries: entries,
            directionFilter: .all,
            accountFilter: .unknown,
            searchText: "",
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )
        XCTAssertEqual(onlyUnassigned.flatMap(\.entries).map(\.merchant), ["Metro Cash"])

        let searchAmount = TimelineLedgerBuilder.filterAndGroup(
            entries: entries,
            directionFilter: .all,
            accountFilter: .all,
            searchText: "1290",
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )
        XCTAssertEqual(searchAmount.flatMap(\.entries).map(\.merchant), ["Blinkit"])
    }

    func testGroundedEditorDraftSupportsMultiWordFieldsCrossFieldReassignAndDirectionFallback() {
        let source = "INR 1,450.00 debited from HDFC A/c XX4821 at MTR Lalbagh on 04-Dec."
        var draft = GroundedEditorDraft(
            mode: .review,
            sourceText: source,
            tokens: GroundedWordTokenizer.tokenize(source),
            currencyCode: "INR",
            isManualFallbackExpanded: false
        )

        draft.activeField = .merchant
        draft.tapToken(at: 8)
        draft.tapToken(at: 9)
        XCTAssertEqual(draft.merchantTokenIndices, [8, 9])
        XCTAssertEqual(draft.resolvedMerchant, "MTR Lalbagh")
        XCTAssertEqual(draft.merchantSpan?.text, "MTR Lalbagh")

        draft.activeField = .amount
        draft.tapToken(at: 0)
        draft.tapToken(at: 1)
        XCTAssertEqual(draft.amountTokenIndices, [0, 1])
        XCTAssertEqual(draft.resolvedAmountMinorUnits, 145_000)
        XCTAssertEqual(draft.amountSpan?.text, "INR 1,450.00")

        draft.activeField = .amount
        draft.tapToken(at: 8)
        XCTAssertNotNil(draft.lastAssignmentError)
        XCTAssertEqual(draft.amountTokenIndices, [0, 1])
        XCTAssertEqual(draft.merchantTokenIndices, [8, 9])

        draft.activeField = .direction
        draft.tapToken(at: 2)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.directionSpan?.text, "debited")
        draft.setDirection(.credit)
        XCTAssertEqual(draft.direction, .credit)

        draft.activeField = .account
        draft.tapToken(at: 4)
        draft.tapToken(at: 5)
        draft.tapToken(at: 6)
        XCTAssertEqual(draft.accountTokenIndices, [4, 5, 6])
        XCTAssertEqual(draft.accountReference, "4821")
        XCTAssertEqual(draft.accountSpan?.text, "HDFC A/c XX4821")
        XCTAssertEqual(draft.newAccountBank, "HDFC")
        XCTAssertEqual(draft.newAccountName, "HDFC ••4821")

        draft.activeField = .direction
        draft.tapToken(at: 8)
        XCTAssertEqual(draft.directionTokenIndex, 8)
        XCTAssertFalse(draft.merchantTokenIndices.contains(8))

        draft.activeField = .account
        draft.tapToken(at: 4)
        draft.tapToken(at: 5)
        draft.tapToken(at: 6)
        XCTAssertTrue(draft.accountTokenIndices.isEmpty)
        XCTAssertFalse(draft.createNewAccount)
        XCTAssertEqual(draft.newAccountName, "")
        XCTAssertEqual(draft.fieldDisplayValue(for: .account), "Tap words")
    }

    func testEditDraftAutoSeedsFromSavedTransactionAndExpandsFallbackWhenSourceMissing() {
        let source = "Sent Rs.640.00 from HDFC A/c *4821 to Blue Tokai on 04-12-26."
        let account = Account(name: "HDFC ··4821", bank: "HDFC", kind: .account, suffix: "4821")
        let tx = Transaction(
            amountMinorUnits: 64_000,
            currencyCode: "INR",
            merchant: "Blue Tokai",
            occurredAt: TestFixtures.receivedAt,
            direction: .debit,
            accountID: account.id,
            accountLabel: "HDFC ··4821",
            parserName: "test",
            reviewState: .confirmed,
            sourceAlertID: UUID(),
            amountEvidenceText: "Rs.640.00",
            dateEvidenceText: nil
        )

        let seeded = GroundedEditorDraft.forEdit(transaction: tx, sourceBody: source, accounts: [account])
        XCTAssertFalse(seeded.isManualFallbackExpanded)
        XCTAssertEqual(seeded.amountTokenIndices, [1])
        XCTAssertEqual(seeded.directionTokenIndex, 0)
        XCTAssertEqual(seeded.accountTokenIndices, [5])
        XCTAssertEqual(seeded.merchantTokenIndices, [7, 8])
        XCTAssertEqual(seeded.resolvedAmountMinorUnits, 64_000)

        let missingSource = GroundedEditorDraft.forEdit(transaction: tx, sourceBody: "", accounts: [account])
        XCTAssertTrue(missingSource.isManualFallbackExpanded)
        XCTAssertTrue(missingSource.tokens.isEmpty)
        XCTAssertEqual(missingSource.resolvedMerchant, "Blue Tokai")
    }

    @MainActor
    func testMultiWordAmountAndAccountGroundedReviewPersistsToStore() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let store = SmsProcessingStore(modelContainer: database.container)

        let body = "INR 1,450.00 debited from HDFC A/c *4821 at MTR Lalbagh on 04-Dec."
        let alert = TestFixtures.makeAlert(body: body, sender: "AX-HDFCBK")
        context.insert(alert)
        try context.save()

        let snapshot = try TestFixtures.makeSnapshot(context: context, alert: alert, trigger: "manual")
        let claim = try await store.claim(operationID: snapshot.operationID, now: TestFixtures.receivedAt)
        let reviewID = try await store.retainForReview(
            claim,
            reasons: ["account_resolution_unresolved"],
            now: TestFixtures.receivedAt
        )
        let details = try await store.loadReviewDetails(reviewCaseID: reviewID)

        var draft = GroundedEditorDraft.forReview(details: details, accounts: [])
        draft.activeField = .amount
        draft.tapToken(at: 0)
        draft.tapToken(at: 1)
        draft.activeField = .direction
        draft.tapToken(at: 2)
        draft.activeField = .account
        draft.tapToken(at: 4)
        draft.tapToken(at: 5)
        draft.tapToken(at: 6)
        draft.activeField = .merchant
        draft.tapToken(at: 8)
        draft.tapToken(at: 9)

        let submission = try GroundedEditorCommandBuilder.buildReviewSubmission(
            draft: draft,
            details: details
        )
        _ = try await store.resolveReview(
            ReviewCommand(
                actionID: UUID(),
                reviewCaseID: reviewID,
                expectedRevision: details.reviewRevision,
                kind: submission.kind,
                corrections: submission.corrections,
                retryConfiguration: nil
            ),
            now: TestFixtures.receivedAt
        )

        let verifyContext = ModelContext(database.container)
        let savedTx = try XCTUnwrap(verifyContext.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(savedTx.amountMinorUnits, 145_000)
        XCTAssertEqual(savedTx.currencyCode, "INR")
        XCTAssertEqual(savedTx.direction, .debit)
        XCTAssertEqual(savedTx.merchant.lowercased(), "mtr lalbagh")
        XCTAssertEqual(savedTx.amountEvidenceText, "INR 1,450.00")

        let savedAccount = try XCTUnwrap(verifyContext.fetch(FetchDescriptor<Account>()).first)
        XCTAssertEqual(savedAccount.bank, "HDFC")
        XCTAssertEqual(savedAccount.suffix, "4821")
        XCTAssertEqual(savedAccount.name, "HDFC ••4821")
    }

    @MainActor
    func testGroundedEditorSavesReviewAndEditCorrectionsAndRejectsTombstoneInStore() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let store = SmsProcessingStore(modelContainer: database.container)

        let alert = TestFixtures.makeAlert(body: TestFixtures.validBody, sender: "AX-HDFCBK")
        context.insert(alert)
        try context.save()

        let snapshot = try TestFixtures.makeSnapshot(context: context, alert: alert, trigger: "manual")
        let claim = try await store.claim(operationID: snapshot.operationID, now: TestFixtures.receivedAt)
        let reviewID = try await store.retainForReview(
            claim,
            reasons: ["account_resolution_unresolved"],
            now: TestFixtures.receivedAt
        )
        let details = try await store.loadReviewDetails(reviewCaseID: reviewID)

        var reviewDraft = GroundedEditorDraft.forReview(details: details, accounts: [])
        reviewDraft.activeField = .amount
        reviewDraft.tapToken(at: 2)
        reviewDraft.activeField = .direction
        reviewDraft.tapToken(at: 3)
        reviewDraft.activeField = .account
        reviewDraft.tapToken(at: 6)
        reviewDraft.activeField = .merchant
        reviewDraft.tapToken(at: 10)
        reviewDraft.tapToken(at: 11)

        let submission = try GroundedEditorCommandBuilder.buildReviewSubmission(
            draft: reviewDraft,
            details: details
        )
        let reviewCommand = ReviewCommand(
            actionID: UUID(),
            reviewCaseID: reviewID,
            expectedRevision: details.reviewRevision,
            kind: submission.kind,
            corrections: submission.corrections,
            retryConfiguration: nil
        )
        _ = try await store.resolveReview(reviewCommand, now: TestFixtures.receivedAt)

        let verificationContext = ModelContext(database.container)
        let savedTx = try XCTUnwrap(
            verificationContext.fetch(FetchDescriptor<Transaction>()).first
        )
        XCTAssertEqual(savedTx.amountMinorUnits, 50_000)
        XCTAssertEqual(savedTx.direction, .debit)
        XCTAssertEqual(savedTx.merchant.lowercased(), "demo store.")
        let accountID = try XCTUnwrap(savedTx.accountID)

        var editDraft = GroundedEditorDraft.forEdit(
            transaction: savedTx,
            sourceBody: TestFixtures.validBody,
            accounts: try verificationContext.fetch(FetchDescriptor<Account>())
        )
        editDraft.customMerchant = "Demo Coffee Roasters"
        editDraft.setDirection(.credit)

        let revisions = try verificationContext.fetch(FetchDescriptor<SmsTransactionRevision>())
        let previous = revisions.filter(\.isCurrentProjection).max { $0.revision < $1.revision }
        let editCommand = try GroundedEditorCommandBuilder.buildEditCommand(
            draft: editDraft,
            transaction: savedTx,
            resolvedAccountID: accountID,
            previousRevision: previous
        )
        let editReceipt = try await store.editTransactionProjection(editCommand, now: TestFixtures.receivedAt)
        XCTAssertEqual(editReceipt.resultingRevision, 1)

        let postEditContext = ModelContext(database.container)
        let updatedTx = try XCTUnwrap(postEditContext.fetch(FetchDescriptor<Transaction>()).first)
        XCTAssertEqual(updatedTx.merchant, "Demo Coffee Roasters")
        XCTAssertEqual(updatedTx.direction, .credit)
        XCTAssertTrue(updatedTx.isEdited)
        XCTAssertEqual(try postEditContext.fetch(FetchDescriptor<SmsTransactionRevision>()).count, 2)

        let rejectAlert = TestFixtures.makeAlert(body: "OTP 481920 for login.", sender: "AX-TEST")
        postEditContext.insert(rejectAlert)
        try postEditContext.save()
        let rejectSnapshot = try TestFixtures.makeSnapshot(
            context: postEditContext,
            alert: rejectAlert,
            trigger: "manual"
        )
        let rejectClaim = try await store.claim(
            operationID: rejectSnapshot.operationID,
            now: TestFixtures.receivedAt
        )
        let rejectReviewID = try await store.retainForReview(
            rejectClaim,
            reasons: ["extractor_abstained"],
            now: TestFixtures.receivedAt
        )
        _ = try await store.resolveReview(
            ReviewCommand(
                actionID: UUID(),
                reviewCaseID: rejectReviewID,
                expectedRevision: 0,
                kind: .reject,
                corrections: [],
                retryConfiguration: nil
            ),
            now: TestFixtures.receivedAt
        )

        let tombstoneContext = ModelContext(database.container)
        let targetID = rejectAlert.id
        let tombstonedAlert = try XCTUnwrap(
            tombstoneContext.fetch(FetchDescriptor<InboxAlert>(predicate: #Predicate { $0.id == targetID })).first
        )
        XCTAssertEqual(tombstonedAlert.status, .rejected)
        XCTAssertEqual(tombstonedAlert.rawBody, "")
    }

    func testSavedAccountSelectionUpdatesAccountFieldDisplayAndGuardsOutOfBoundsDirectionToken() {
        let account = Account(name: "HDFC ··4821", bank: "HDFC", kind: .card, suffix: "4821")
        var draft = GroundedEditorDraft(
            mode: .edit,
            sourceText: "Debited 500",
            tokens: GroundedWordTokenizer.tokenize("Debited 500"),
            direction: .debit,
            currencyCode: "INR",
            selectedAccountID: account.id,
            createNewAccount: false,
            isManualFallbackExpanded: true
        )

        XCTAssertEqual(
            draft.fieldDisplayValue(for: .account, accounts: [account]),
            TransactionAccountFilter.displayLabel(for: account)
        )

        draft.directionTokenIndex = 99
        XCTAssertNil(draft.directionSpan)
        XCTAssertEqual(draft.fieldDisplayValue(for: .direction), "Debit (Out)")
    }

    func testValidateEditDraftAndManualFollowUpCorrectionsAndRevision() throws {
        let account = Account(name: "HDFC ··4821", bank: "HDFC", kind: .card, suffix: "4821")
        var invalidDraft = GroundedEditorDraft(
            mode: .edit,
            sourceText: "",
            tokens: [],
            direction: .debit,
            currencyCode: "INR",
            customMerchant: "",
            customAmountText: "500",
            selectedAccountID: account.id,
            createNewAccount: false,
            isManualFallbackExpanded: true
        )
        XCTAssertThrowsError(try GroundedEditorCommandBuilder.validateEditDraft(invalidDraft, accounts: [account])) {
            error in
            XCTAssertEqual(error as? GroundedEditorSubmissionError, .missingMerchant)
        }

        invalidDraft.customMerchant = "Blue Tokai"
        XCTAssertNoThrow(try GroundedEditorCommandBuilder.validateEditDraft(invalidDraft, accounts: [account]))

        let tx = Transaction(
            amountMinorUnits: 50_000,
            currencyCode: "INR",
            merchant: "Unspecified counterparty",
            occurredAt: TestFixtures.receivedAt,
            direction: .debit,
            accountID: account.id,
            accountLabel: account.name,
            parserName: "test",
            reviewState: .confirmed,
            sourceAlertID: UUID(),
            amountEvidenceText: "500.00",
            dateEvidenceText: nil
        )
        let priorRevision = SmsTransactionRevision(
            transactionID: tx.id,
            sourceAlertID: tx.sourceAlertID,
            stableEventID: tx.id,
            revision: 2,
            previousRevisionID: nil,
            operationID: nil,
            feedbackActionID: nil,
            amountMinorUnits: tx.amountMinorUnits,
            currencyCode: tx.currencyCode,
            currencyScale: 2,
            direction: tx.directionRawValue,
            merchant: tx.merchant,
            accountID: account.id,
            occurredAt: tx.occurredAt,
            provenance: "user_confirmed_source_span_revision",
            isCurrentProjection: true,
            createdAt: TestFixtures.receivedAt
        )
        let followUp = GroundedManualFollowUp(
            merchant: "Blue Tokai",
            amountMinorUnits: 64_000,
            direction: .debit,
            currencyCode: "INR",
            changedMerchant: true,
            changedAmount: true
        )

        let command = GroundedEditorCommandBuilder.buildManualFollowUpEditCommand(
            followUp: followUp,
            transaction: tx,
            accountID: account.id,
            previousRevision: priorRevision
        )
        XCTAssertEqual(command.expectedRevision, 2)
        XCTAssertEqual(command.corrections.map(\.field), ["counterparty", "amount_minor_units"])
        XCTAssertEqual(command.corrections.map(\.newValue), ["Blue Tokai", "64000"])
    }
}
