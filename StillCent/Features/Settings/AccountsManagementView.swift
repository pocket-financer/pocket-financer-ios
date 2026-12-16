import SwiftData
import SwiftUI

struct AccountsManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query private var transactions: [Transaction]

    @State private var renamingAccount: Account?
    @State private var renameNameText = ""
    @State private var renameBankText = ""

    @State private var mergingSourceAccount: Account?
    @State private var mergeTargetAccountID: UUID?

    @State private var errorMessage: String?

    private var transactionCountsByAccountID: [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for tx in transactions {
            if let accountID = tx.accountID {
                counts[accountID, default: 0] += 1
            }
        }
        return counts
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(
                    "Auto-created cards, Wallet passes, bank accounts, and payment apps live here. "
                        + "Rename any account or merge duplicates (such as an Apple Pay pass with its bank card)."
                )
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)

                if accounts.isEmpty {
                    Text(
                        "No saved accounts yet. Accounts are created automatically from Apple Pay, "
                            + "notifications, or SMS."
                    )
                    .font(DirectionBFont.body)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                            accountRow(account)
                            if index < accounts.count - 1 {
                                DirectionBHairlineRule()
                            }
                        }
                    }
                    .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
                }
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("accounts-management-view")
        .sheet(item: $renamingAccount) { account in
            renameSheet(for: account)
        }
        .sheet(item: $mergingSourceAccount) { source in
            mergeSheet(from: source)
        }
        .alert(
            "Accounts",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func accountRow(_ account: Account) -> some View {
        let txCount = transactionCountsByAccountID[account.id] ?? 0
        let label = TransactionAccountFilter.displayLabel(for: account)

        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: TransactionAccountFilter.systemImage(for: account.kind))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DirectionBColor.inkPrimary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(account.resolutionKind.displayName.uppercased())
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)

                    Text("·")
                        .foregroundStyle(DirectionBColor.inkMuted)

                    Text("\(txCount) \(txCount == 1 ? "entry" : "entries")")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Menu {
                Button {
                    renameNameText = account.name
                    renameBankText = account.bank
                    renamingAccount = account
                } label: {
                    Label("Rename", systemImage: "pencil")
                }

                if accounts.count > 1 {
                    Button {
                        mergeTargetAccountID = accounts.first { $0.id != account.id }?.id
                        mergingSourceAccount = account
                    } label: {
                        Label("Merge Into…", systemImage: "arrow.triangle.merge")
                    }
                }
            } label: {
                Text("Edit")
                    .font(DirectionBFont.monoSmall)
                    .foregroundStyle(DirectionBColor.vermilion)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .directionBRecessed(cornerRadius: DirectionBRadius.chip)
            }
            .accessibilityIdentifier("account-manage-menu-\(account.id.uuidString.lowercased())")
        }
        .padding(14)
    }

    private func renameSheet(for account: Account) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DISPLAY NAME")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    TextField("Account name", text: $renameNameText)
                        .font(DirectionBFont.body)
                        .padding(12)
                        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
                        .accessibilityIdentifier("rename-account-name-field")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("INSTITUTION / APP")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    TextField("Bank or app (optional)", text: $renameBankText)
                        .font(DirectionBFont.body)
                        .padding(12)
                        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
                }

                Spacer()
            }
            .padding(16)
            .directionBCanvas()
            .navigationTitle("Rename Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { renamingAccount = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        performRename(account: account)
                    }
                    .disabled(renameNameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("rename-account-save-button")
                }
            }
        }
        .presentationDetents([.medium])
        .sensitiveSceneCover()
    }

    private func mergeSheet(from source: Account) -> some View {
        let targets = accounts.filter { $0.id != source.id }
        let sourceLabel = TransactionAccountFilter.displayLabel(for: source)
        let txCount = transactionCountsByAccountID[source.id] ?? 0

        return NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("MERGING FROM")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    Text("\(sourceLabel) · \(txCount) \(txCount == 1 ? "transaction" : "transactions")")
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("MERGE INTO")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    Picker("Target Account", selection: $mergeTargetAccountID) {
                        ForEach(targets) { target in
                            Text(TransactionAccountFilter.displayLabel(for: target))
                                .tag(Optional(target.id))
                        }
                    }
                    .pickerStyle(.inline)
                    .directionBCard(padding: 4, cornerRadius: DirectionBRadius.card)
                }

                Text(
                    "All transactions and aliases from \(sourceLabel) move into the selected account so future alerts route together."
                )
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)

                Spacer()
            }
            .padding(16)
            .directionBCanvas()
            .navigationTitle("Merge Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { mergingSourceAccount = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        if let targetID = mergeTargetAccountID {
                            performMerge(source: source, targetID: targetID)
                        }
                    }
                    .disabled(mergeTargetAccountID == nil)
                    .accessibilityIdentifier("merge-accounts-confirm-button")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sensitiveSceneCover()
    }

    private func performRename(account: Account) {
        let accountID = account.id
        let newName = renameNameText
        let newBank = renameBankText
        let container = modelContext.container
        Task { @MainActor in
            do {
                try await SmsProcessingStore.shared(for: container)
                    .renameAccount(accountID: accountID, newName: newName, newBank: newBank)
                renamingAccount = nil
            } catch {
                errorMessage = "Could not rename account. Please try again."
            }
        }
    }

    private func performMerge(source: Account, targetID: UUID) {
        let sourceID = source.id
        let container = modelContext.container
        Task { @MainActor in
            do {
                try await SmsProcessingStore.shared(for: container)
                    .mergeAccounts(sourceAccountID: sourceID, into: targetID)
                mergingSourceAccount = nil
            } catch {
                errorMessage = "Could not merge accounts. Please try again."
            }
        }
    }
}
