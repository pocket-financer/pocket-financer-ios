import Foundation
import XCTest

@testable import PocketFinancer

@MainActor
final class TransactionAccountFilterTests: XCTestCase {
    // MARK: - Helpers

    private func makeAccount(
        id: UUID = UUID(),
        name: String = "Primary Account",
        bank: String = "HDFC",
        kind: AccountKind = .account,
        suffix: String? = "1234"
    ) -> Account {
        Account(
            id: id,
            name: name,
            bank: bank,
            kind: kind,
            suffix: suffix
        )
    }

    private func makeTransaction(
        merchant: String = "Demo Store",
        accountID: UUID? = nil,
        accountLabel: String? = nil,
        reviewState: ReviewState = .confirmed
    ) -> Transaction {
        Transaction(
            amountMinorUnits: 50_000,
            currencyCode: "INR",
            merchant: merchant,
            occurredAt: TestFixtures.receivedAt,
            direction: .debit,
            accountID: accountID,
            accountLabel: accountLabel,
            parserName: "test",
            reviewState: reviewState,
            sourceAlertID: UUID(),
            amountEvidenceText: "Rs.500.00",
            dateEvidenceText: "05-08-2026"
        )
    }

    // MARK: - Filter Visibility

    func testShouldShowFilterVisibilityMatrix() {
        let accountA = makeAccount(name: "A/c 1234", bank: "HDFC", suffix: "1234")
        let accountB = makeAccount(name: "Card 4321", bank: "ICICI", kind: .card, suffix: "4321")
        let assignedTx = makeTransaction(accountID: accountA.id, accountLabel: "HDFC ••1234")
        let unassignedTx = makeTransaction(accountID: nil, accountLabel: nil)

        // 0 accounts, no transactions -> hidden
        XCTAssertFalse(
            TransactionAccountFilter.shouldShowFilter(accounts: [], transactions: [])
        )
        // 0 accounts, only unassigned transactions (1 bucket) -> hidden
        XCTAssertFalse(
            TransactionAccountFilter.shouldShowFilter(accounts: [], transactions: [unassignedTx])
        )
        // 1 account, no transactions -> hidden
        XCTAssertFalse(
            TransactionAccountFilter.shouldShowFilter(accounts: [accountA], transactions: [])
        )
        // 1 account, only assigned transactions -> hidden
        XCTAssertFalse(
            TransactionAccountFilter.shouldShowFilter(
                accounts: [accountA],
                transactions: [assignedTx]
            )
        )
        // 1 account + unassigned transaction (2 buckets) -> shown
        XCTAssertTrue(
            TransactionAccountFilter.shouldShowFilter(
                accounts: [accountA],
                transactions: [assignedTx, unassignedTx]
            )
        )
        // Multiple accounts, even with no transactions -> shown
        XCTAssertTrue(
            TransactionAccountFilter.shouldShowFilter(
                accounts: [accountA, accountB],
                transactions: []
            )
        )
    }

    // MARK: - Matching & Filtering

    func testIsActiveAndMatchesAccountID() {
        let accountA = UUID()
        let accountB = UUID()

        XCTAssertFalse(TransactionAccountFilter.all.isActive)
        XCTAssertTrue(TransactionAccountFilter.account(accountA).isActive)
        XCTAssertTrue(TransactionAccountFilter.unknown.isActive)

        XCTAssertTrue(TransactionAccountFilter.all.matches(accountID: accountA))
        XCTAssertTrue(TransactionAccountFilter.all.matches(accountID: nil))

        XCTAssertTrue(TransactionAccountFilter.account(accountA).matches(accountID: accountA))
        XCTAssertFalse(TransactionAccountFilter.account(accountA).matches(accountID: accountB))
        XCTAssertFalse(TransactionAccountFilter.account(accountA).matches(accountID: nil))

        XCTAssertTrue(TransactionAccountFilter.unknown.matches(accountID: nil))
        XCTAssertFalse(TransactionAccountFilter.unknown.matches(accountID: accountA))
    }

    func testFilteredTransactionsAcrossConfirmedAndReviewStatesWithSearch() {
        let accountA = UUID()
        let accountB = UUID()

        let confirmedA = makeTransaction(
            merchant: "Blue Bottle Coffee",
            accountID: accountA,
            accountLabel: "HDFC ••1234",
            reviewState: .confirmed
        )
        let confirmedB = makeTransaction(
            merchant: "Coffee Roasters",
            accountID: accountB,
            accountLabel: "ICICI ••4321",
            reviewState: .confirmed
        )
        let confirmedUnknown = makeTransaction(
            merchant: "Corner Cafe",
            accountID: nil,
            accountLabel: nil,
            reviewState: .confirmed
        )
        let reviewA = makeTransaction(
            merchant: "Unknown Coffee",
            accountID: accountA,
            accountLabel: "HDFC ••1234",
            reviewState: .needsReview
        )
        let reviewUnknown = makeTransaction(
            merchant: "Mystery Merchant",
            accountID: nil,
            accountLabel: nil,
            reviewState: .needsReview
        )
        let allTransactions = [
            confirmedA, confirmedB, confirmedUnknown, reviewA, reviewUnknown,
        ]

        // .all separates by reviewState
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .confirmed,
                accountFilter: .all,
                searchText: ""
            ).map(\.id),
            [confirmedA.id, confirmedB.id, confirmedUnknown.id]
        )
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .needsReview,
                accountFilter: .all,
                searchText: ""
            ).map(\.id),
            [reviewA.id, reviewUnknown.id]
        )

        // .account(UUID) across confirmed and review
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .confirmed,
                accountFilter: .account(accountA),
                searchText: ""
            ).map(\.id),
            [confirmedA.id]
        )
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .needsReview,
                accountFilter: .account(accountA),
                searchText: ""
            ).map(\.id),
            [reviewA.id]
        )

        // .unknown matches nil accountID across both states
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .confirmed,
                accountFilter: .unknown,
                searchText: ""
            ).map(\.id),
            [confirmedUnknown.id]
        )
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .needsReview,
                accountFilter: .unknown,
                searchText: ""
            ).map(\.id),
            [reviewUnknown.id]
        )

        // Combined account filter + merchant search (case-insensitive)
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .confirmed,
                accountFilter: .account(accountA),
                searchText: "coffee"
            ).map(\.id),
            [confirmedA.id]
        )
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .confirmed,
                accountFilter: .account(accountB),
                searchText: "bottle"
            ),
            []
        )

        // Search matching accountLabel
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                allTransactions,
                reviewState: .confirmed,
                accountFilter: .all,
                searchText: "4321"
            ).map(\.id),
            [confirmedB.id]
        )
    }

    // MARK: - Option Ordering & Unknown Inclusion

    func testOptionsOrderingAndConditionalUnknownAccount() {
        let idLower = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let idHigher = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

        let zeta = makeAccount(name: "Zeta", bank: "Zeta Bank", kind: .card, suffix: "9999")
        let alphaSecond = makeAccount(
            id: idHigher,
            name: "Alpha",
            bank: "alpha bank",
            kind: .account,
            suffix: "1111"
        )
        let alphaFirst = makeAccount(
            id: idLower,
            name: "Alpha",
            bank: "Alpha Bank",
            kind: .card,
            suffix: "1111"
        )
        let assignedTx = makeTransaction(accountID: zeta.id)
        let unassignedTx = makeTransaction(accountID: nil)

        // Without unassigned transactions -> Unknown Account is omitted
        let optionsWithoutUnknown = TransactionAccountFilter.options(
            accounts: [zeta, alphaSecond, alphaFirst],
            transactions: [assignedTx]
        )
        XCTAssertEqual(
            optionsWithoutUnknown,
            [
                TransactionAccountFilterOption(
                    filter: .all,
                    title: "All Accounts",
                    systemImage: "tray.full"
                ),
                TransactionAccountFilterOption(
                    filter: .account(idLower),
                    title: "Alpha Bank ••1111",
                    systemImage: "creditcard"
                ),
                TransactionAccountFilterOption(
                    filter: .account(idHigher),
                    title: "alpha bank ••1111",
                    systemImage: "building.columns"
                ),
                TransactionAccountFilterOption(
                    filter: .account(zeta.id),
                    title: "Zeta Bank ••9999",
                    systemImage: "creditcard"
                ),
            ]
        )
        XCTAssertEqual(optionsWithoutUnknown.map(\.id), optionsWithoutUnknown.map(\.filter))

        // With an unassigned transaction -> Unknown Account is appended at the end
        let optionsWithUnknown = TransactionAccountFilter.options(
            accounts: [zeta],
            transactions: [assignedTx, unassignedTx]
        )
        XCTAssertEqual(
            optionsWithUnknown.last,
            TransactionAccountFilterOption(
                filter: .unknown,
                title: "Unknown Account",
                systemImage: "questionmark.circle"
            )
        )
    }

    // MARK: - Display Label Formatting & Symbols

    func testDisplayLabelFormattingAndFallbacks() {
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "A/c XX4321", bank: " HDFC ", suffix: "XXXXXX4321")
            ),
            "HDFC ••4321"
        )
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "Card", bank: "ICICI", suffix: "••8888")
            ),
            "ICICI ••8888"
        )
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "A/c XX4321", bank: "  ", suffix: "4321")
            ),
            "A/c XX4321"
        )
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "Everyday Checking", bank: "", suffix: "4321")
            ),
            "Everyday Checking ••4321"
        )
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "", bank: "", suffix: "4321")
            ),
            "••4321"
        )
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "UPI Primary", bank: "HDFC", suffix: nil)
            ),
            "UPI Primary"
        )
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "  ", bank: "Axis Bank", suffix: "   ")
            ),
            "Axis Bank"
        )
        XCTAssertEqual(
            TransactionAccountFilter.displayLabel(
                for: makeAccount(name: "", bank: "", suffix: nil)
            ),
            "Unknown Account"
        )
    }

    func testAccountKindSymbolMappingAndActiveSystemImage() {
        XCTAssertEqual(TransactionAccountFilter.systemImage(for: .card), "creditcard")
        XCTAssertEqual(TransactionAccountFilter.systemImage(for: .account), "building.columns")
        XCTAssertEqual(TransactionAccountFilter.systemImage(for: .unknown), "questionmark.circle")

        let cardAccount = makeAccount(kind: .card, suffix: "1111")
        let bankAccount = makeAccount(kind: .account, suffix: "2222")
        let accounts = [cardAccount, bankAccount]

        XCTAssertEqual(
            TransactionAccountFilter.all.activeSystemImage(accounts: accounts),
            "line.3.horizontal.decrease.circle"
        )
        XCTAssertEqual(
            TransactionAccountFilter.unknown.activeSystemImage(accounts: accounts),
            "questionmark.circle"
        )
        XCTAssertEqual(
            TransactionAccountFilter.account(cardAccount.id).activeSystemImage(accounts: accounts),
            "creditcard"
        )
        XCTAssertEqual(
            TransactionAccountFilter.account(bankAccount.id).activeSystemImage(accounts: accounts),
            "building.columns"
        )
    }

    // MARK: - Missing / Deleted Selected Account & Empty States

    func testDeletedSelectedAccountHandledGracefully() {
        let deletedID = UUID()
        let existingAccount = makeAccount(bank: "HDFC", suffix: "1234")
        let existingTx = makeTransaction(accountID: existingAccount.id, reviewState: .confirmed)
        let filter = TransactionAccountFilter.account(deletedID)

        XCTAssertEqual(filter.activeLabel(accounts: [existingAccount]), "Selected Account")
        XCTAssertEqual(filter.activeSystemImage(accounts: [existingAccount]), "creditcard")
        XCTAssertEqual(
            TransactionAccountFilter.filteredTransactions(
                [existingTx],
                reviewState: .confirmed,
                accountFilter: filter,
                searchText: ""
            ),
            []
        )

        let empty = TransactionAccountFilter.emptyState(
            accountFilter: filter,
            searchText: "",
            accounts: [existingAccount]
        )
        XCTAssertEqual(
            empty,
            TransactionEmptyState(
                title: "No transactions for Selected Account",
                detail: "There are no transactions recorded for Selected Account.",
                actionTitle: "Show All Accounts"
            )
        )
    }

    func testEmptyStateVariants() {
        let account = makeAccount(bank: "HDFC", suffix: "4321")

        XCTAssertEqual(
            TransactionAccountFilter.emptyState(
                accountFilter: .account(account.id),
                searchText: "",
                accounts: [account]
            ),
            TransactionEmptyState(
                title: "No transactions for HDFC ••4321",
                detail: "There are no transactions recorded for HDFC ••4321.",
                actionTitle: "Show All Accounts"
            )
        )

        XCTAssertEqual(
            TransactionAccountFilter.emptyState(
                accountFilter: .account(account.id),
                searchText: "Coffee",
                accounts: [account]
            ),
            TransactionEmptyState(
                title: "No transactions for HDFC ••4321",
                detail: "No transactions for HDFC ••4321 match \"Coffee\".",
                actionTitle: "Show All Accounts"
            )
        )

        XCTAssertEqual(
            TransactionAccountFilter.emptyState(
                accountFilter: .unknown,
                searchText: "",
                accounts: [account]
            ),
            TransactionEmptyState(
                title: "No transactions for Unknown Account",
                detail: "There are no transactions recorded for Unknown Account.",
                actionTitle: "Show All Accounts"
            )
        )

        XCTAssertEqual(
            TransactionAccountFilter.emptyState(
                accountFilter: .all,
                searchText: "Groceries",
                accounts: [account]
            ),
            TransactionEmptyState(
                title: "No matches",
                detail: "Try a different counterparty or account.",
                actionTitle: nil
            )
        )

        XCTAssertEqual(
            TransactionAccountFilter.emptyState(
                accountFilter: .all,
                searchText: "",
                accounts: [account]
            ),
            TransactionEmptyState(
                title: "No transactions",
                detail: "Use the plus button to try a synthetic transaction alert.",
                actionTitle: nil
            )
        )
    }
}
