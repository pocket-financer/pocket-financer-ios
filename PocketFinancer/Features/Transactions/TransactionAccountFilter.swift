import Foundation

enum TransactionAccountFilter: Equatable, Hashable, Sendable {
    case all
    case account(UUID)
    case unknown

    var isActive: Bool {
        self != .all
    }

    func matches(accountID: UUID?) -> Bool {
        switch self {
        case .all:
            true
        case .account(let selectedAccountID):
            accountID == selectedAccountID
        case .unknown:
            accountID == nil
        }
    }

    func activeLabel(accounts: [Account]) -> String? {
        switch self {
        case .all:
            return nil
        case .unknown:
            return "Unknown Account"
        case .account(let selectedAccountID):
            if let account = accounts.first(where: { $0.id == selectedAccountID }) {
                return Self.displayLabel(for: account)
            }
            return "Selected Account"
        }
    }

    func activeSystemImage(accounts: [Account]) -> String {
        switch self {
        case .all:
            return "line.3.horizontal.decrease.circle"
        case .unknown:
            return Self.systemImage(for: .unknown)
        case .account(let selectedAccountID):
            if let account = accounts.first(where: { $0.id == selectedAccountID }) {
                return Self.systemImage(for: account.kind)
            }
            return "creditcard"
        }
    }

    static func hasUnassignedTransactions(in transactions: [Transaction]) -> Bool {
        transactions.contains { $0.accountID == nil }
    }

    static func shouldShowFilter(accounts: [Account], transactions: [Transaction]) -> Bool {
        let hasUnassigned = hasUnassignedTransactions(in: transactions)
        let distinctBucketCount = accounts.count + (hasUnassigned ? 1 : 0)
        return distinctBucketCount > 1
    }

    static func options(
        accounts: [Account],
        transactions: [Transaction]
    ) -> [TransactionAccountFilterOption] {
        var result: [TransactionAccountFilterOption] = [
            TransactionAccountFilterOption(
                filter: .all,
                title: "All Accounts",
                systemImage: "tray.full"
            )
        ]

        let sortedAccounts = accounts.sorted { lhs, rhs in
            let lhsLabel = displayLabel(for: lhs)
            let rhsLabel = displayLabel(for: rhs)
            let comparison = lhsLabel.localizedCaseInsensitiveCompare(rhsLabel)
            if comparison == .orderedSame {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return comparison == .orderedAscending
        }

        for account in sortedAccounts {
            result.append(
                TransactionAccountFilterOption(
                    filter: .account(account.id),
                    title: displayLabel(for: account),
                    systemImage: systemImage(for: account.kind)
                )
            )
        }

        if hasUnassignedTransactions(in: transactions) {
            result.append(
                TransactionAccountFilterOption(
                    filter: .unknown,
                    title: "Unknown Account",
                    systemImage: systemImage(for: .unknown)
                )
            )
        }

        return result
    }

    nonisolated static func displayLabel(for account: Account) -> String {
        let trimmedBank = account.bank.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSuffix = account.suffix?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !trimmedSuffix.isEmpty {
            let formattedSuffix: String
            if trimmedSuffix.hasPrefix("••") {
                formattedSuffix = trimmedSuffix
            } else {
                formattedSuffix = "••\(trimmedSuffix.suffix(4))"
            }

            if !trimmedBank.isEmpty {
                return "\(trimmedBank) \(formattedSuffix)"
            }
            if !trimmedName.isEmpty {
                let rawDigits = String(trimmedSuffix.suffix(4))
                if trimmedName.contains(rawDigits) {
                    return trimmedName
                }
                return "\(trimmedName) \(formattedSuffix)"
            }
            return formattedSuffix
        }

        if !trimmedName.isEmpty {
            return trimmedName
        }
        if !trimmedBank.isEmpty {
            return trimmedBank
        }
        return "Unknown Account"
    }

    static func systemImage(for kind: AccountKind) -> String {
        switch kind {
        case .card:
            "creditcard"
        case .account:
            "building.columns"
        case .unknown:
            "questionmark.circle"
        }
    }

    static func matchesSearch(_ transaction: Transaction, searchText: String) -> Bool {
        searchText.isEmpty
            || transaction.merchant.localizedCaseInsensitiveContains(searchText)
            || (transaction.accountLabel?.localizedCaseInsensitiveContains(searchText) ?? false)
    }

    static func filteredTransactions(
        _ transactions: [Transaction],
        reviewState: ReviewState,
        accountFilter: TransactionAccountFilter,
        searchText: String
    ) -> [Transaction] {
        transactions.filter { transaction in
            transaction.reviewState == reviewState
                && accountFilter.matches(accountID: transaction.accountID)
                && matchesSearch(transaction, searchText: searchText)
        }
    }

    static func emptyState(
        accountFilter: TransactionAccountFilter,
        searchText: String,
        accounts: [Account]
    ) -> TransactionEmptyState {
        if accountFilter.isActive {
            let label = accountFilter.activeLabel(accounts: accounts) ?? "this account"
            let detail =
                searchText.isEmpty
                ? "There are no transactions recorded for \(label)."
                : "No transactions for \(label) match \"\(searchText)\"."
            return TransactionEmptyState(
                title: "No transactions for \(label)",
                detail: detail,
                actionTitle: "Show All Accounts"
            )
        }

        if !searchText.isEmpty {
            return TransactionEmptyState(
                title: "No matches",
                detail: "Try a different counterparty or account.",
                actionTitle: nil
            )
        }

        return TransactionEmptyState(
            title: "No transactions",
            detail: "Use the plus button to try a synthetic transaction alert.",
            actionTitle: nil
        )
    }
}

struct TransactionAccountFilterOption: Identifiable, Equatable, Hashable, Sendable {
    let filter: TransactionAccountFilter
    let title: String
    let systemImage: String

    var id: TransactionAccountFilter { filter }
}

struct TransactionEmptyState: Equatable, Sendable {
    let title: String
    let detail: String
    let actionTitle: String?
}
