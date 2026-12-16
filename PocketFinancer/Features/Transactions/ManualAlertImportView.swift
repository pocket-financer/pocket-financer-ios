import SwiftData
import SwiftUI

struct ManualAlertImportView: View {
    static let sample = "HDFC Bank: Rs.500.00 debited from a/c XXXXXX0000 on 05-08-2026 at Demo Store."

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Account.name) private var accounts: [Account]

    @State private var counterparty = ""
    @State private var amountText = ""
    @State private var currencyCode = PrimaryCurrencySettings.currentCode
    @State private var direction: TransactionDirection = .debit
    @State private var selectedAccountID: UUID?
    @State private var occurredAt = Date.now

    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                quickEntryContent
                    .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .directionBCanvas()
            .navigationTitle("Manual Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await saveQuickEntry() }
                    }
                    .disabled(!isQuickEntryValid || isSaving)
                    .accessibilityIdentifier("manual-quick-entry-submit")
                }
            }
            .alert(
                "Could not save",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK") {
                    errorMessage = nil
                }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .interactiveDismissDisabled(isSaving)
        .sensitiveSceneCover()
        .onAppear {
            if selectedAccountID == nil {
                selectedAccountID = accounts.first?.id
            }
        }
    }

    private var selectedAccountLabel: String {
        guard let selectedAccountID,
            let account = accounts.first(where: { $0.id == selectedAccountID })
        else {
            return "Cash / Unassigned"
        }
        return TransactionAccountFilter.displayLabel(for: account)
    }

    private var quickEntryContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("TRANSACTION DETAILS")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.horizontal, 4)

                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("COUNTERPARTY")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                        TextField("Coffee shop, person, or merchant", text: $counterparty)
                            .font(DirectionBFont.body)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .accessibilityIdentifier("manual-quick-counterparty")
                    }
                    .padding(12)

                    DirectionBHairlineRule()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("AMOUNT")
                                .font(DirectionBFont.monoEyebrow)
                                .foregroundStyle(DirectionBColor.inkMuted)
                            TextField("0.00", text: $amountText)
                                .keyboardType(.decimalPad)
                                .font(DirectionBFont.monoAmount)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                                .accessibilityIdentifier("manual-quick-amount")
                        }

                        Menu {
                            ForEach(PrimaryCurrencySettings.supportedCodes, id: \.self) { code in
                                Button {
                                    currencyCode = code
                                } label: {
                                    if code == currencyCode {
                                        Label(code, systemImage: "checkmark")
                                    } else {
                                        Text(code)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(currencyCode)
                                Text("▾")
                            }
                            .font(DirectionBFont.monoBadge)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                        }
                        .accessibilityIdentifier("manual-quick-currency")
                    }
                    .padding(12)

                    DirectionBHairlineRule()

                    HStack(spacing: 12) {
                        Text("DIRECTION")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                        Spacer()
                        HStack(spacing: 2) {
                            quickDirectionPill(.debit, title: "Debit (Out)")
                            quickDirectionPill(.credit, title: "Credit (In)")
                        }
                        .padding(2)
                        .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                    }
                    .padding(12)

                    DirectionBHairlineRule()

                    HStack(alignment: .center, spacing: 12) {
                        Text("ACCOUNT")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 12)
                        Menu {
                            Button {
                                selectedAccountID = nil
                            } label: {
                                if selectedAccountID == nil {
                                    Label("Cash / Unassigned", systemImage: "checkmark")
                                } else {
                                    Text("Cash / Unassigned")
                                }
                            }
                            ForEach(accounts) { account in
                                let label = TransactionAccountFilter.displayLabel(for: account)
                                Button {
                                    selectedAccountID = account.id
                                } label: {
                                    if selectedAccountID == account.id {
                                        Label(label, systemImage: "checkmark")
                                    } else {
                                        Text(label)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(selectedAccountLabel)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text("▾")
                                    .foregroundStyle(DirectionBColor.inkMuted)
                            }
                            .font(DirectionBFont.monoBadge)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                        }
                        .accessibilityLabel("Account")
                        .accessibilityValue(selectedAccountLabel)
                        .accessibilityIdentifier("manual-quick-account")
                    }
                    .padding(12)

                    DirectionBHairlineRule()

                    DatePicker("Timestamp", selection: $occurredAt)
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .padding(12)
                }
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
            }

            Text("Saves directly to your local encrypted ledger — ideal for cash or unnotified spends.")
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)
        }
    }

    private func quickDirectionPill(_ target: TransactionDirection, title: String) -> some View {
        let selected = direction == target
        return Button {
            direction = target
        } label: {
            Text(title)
                .font(DirectionBFont.monoBadge)
                .foregroundStyle(selected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(target == .debit ? DirectionBColor.vermilionSoft : DirectionBColor.greenSoft)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("manual-quick-direction-\(target.rawValue)")
    }

    private var isQuickEntryValid: Bool {
        let trimmedCounterparty = counterparty.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCounterparty.isEmpty else { return false }
        return CurrencyFormatter.minorUnits(fromMajorUnitText: amountText, currencyCode: currencyCode) != nil
    }

    private func saveQuickEntry() async {
        guard
            let minorUnits = CurrencyFormatter.minorUnits(
                fromMajorUnitText: amountText,
                currencyCode: currencyCode
            )
        else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await SmsProcessingStore.shared(for: modelContext.container)
                .saveManualTransaction(
                    amountMinorUnits: minorUnits,
                    currencyCode: currencyCode,
                    direction: direction,
                    counterparty: counterparty,
                    accountID: selectedAccountID,
                    occurredAt: occurredAt
                )
            dismiss()
        } catch {
            errorMessage = "Could not save manual entry. Please check the fields and try again."
        }
    }
}
