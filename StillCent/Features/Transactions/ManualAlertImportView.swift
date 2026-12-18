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
    @FocusState private var isAmountFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                quickEntryContent
                    .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .directionBCanvas()
            .navigationTitle("Add Transaction")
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
            isAmountFocused = true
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

    private var currencySymbol: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.locale = Locale(identifier: currencyCode == "INR" ? "en_IN" : Locale.current.identifier)
        return formatter.currencySymbol ?? currencyCode
    }

    private var quickEntryContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            amountHeroCard

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("COUNTERPARTY")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    TextField("Coffee shop, person, or store (optional)", text: $counterparty)
                        .font(DirectionBFont.body)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .accessibilityIdentifier("manual-quick-counterparty")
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

                HStack(alignment: .center, spacing: 12) {
                    Text("DATE & TIME")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 12)
                    DatePicker(
                        "Date & Time",
                        selection: $occurredAt,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .tint(DirectionBColor.vermilion)
                    .accessibilityLabel("Date & Time")
                    .accessibilityIdentifier("manual-quick-date")
                }
                .padding(12)
            }
            .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)

            Text("Saved directly to your local ledger — great for cash or split expenses.")
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)
        }
    }

    private var amountHeroCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 2) {
                quickDirectionPill(.debit, title: "Outflow (−)")
                quickDirectionPill(.credit, title: "Inflow (+)")
            }
            .padding(3)
            .directionBRecessed(cornerRadius: DirectionBRadius.chip)

            HStack(alignment: .center, spacing: 8) {
                Text(currencySymbol)
                    .font(DirectionBFont.tabularMono(.title2, weight: .medium))
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .accessibilityHidden(true)

                TextField("0.00", text: $amountText)
                    .keyboardType(.decimalPad)
                    .font(DirectionBFont.heroFigure)
                    .foregroundStyle(
                        direction == .credit ? DirectionBColor.green : DirectionBColor.inkPrimary
                    )
                    .focused($isAmountFocused)
                    .accessibilityLabel("Amount")
                    .accessibilityIdentifier("manual-quick-amount")

                currencyMenuPill
            }
            .padding(.horizontal, 4)
        }
        .frame(maxWidth: .infinity)
        .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
    }

    private var currencyMenuPill: some View {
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
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
            .font(DirectionBFont.monoBadge)
            .foregroundStyle(DirectionBColor.inkPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .directionBRecessed(cornerRadius: DirectionBRadius.chip)
        }
        .directionBSingleLineReadout()
        .accessibilityLabel("Currency")
        .accessibilityValue(currencyCode)
        .accessibilityIdentifier("manual-quick-currency")
    }

    private func quickDirectionPill(_ target: TransactionDirection, title: String) -> some View {
        let selected = direction == target
        return Button {
            direction = target
        } label: {
            Text(title)
                .font(DirectionBFont.monoBadge)
                .foregroundStyle(
                    selected
                        ? (target == .debit ? DirectionBColor.vermilion : DirectionBColor.green)
                        : DirectionBColor.inkMuted
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(target == .debit ? DirectionBColor.vermilionSoft : DirectionBColor.greenSoft)
                    }
                }
        }
        .buttonStyle(.plain)
        .directionBSingleLineReadout()
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("manual-quick-direction-\(target.rawValue)")
    }

    private var isQuickEntryValid: Bool {
        guard
            let minorUnits = CurrencyFormatter.minorUnits(
                fromMajorUnitText: amountText,
                currencyCode: currencyCode
            )
        else { return false }
        return minorUnits > 0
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
