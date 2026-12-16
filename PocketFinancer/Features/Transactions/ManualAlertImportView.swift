import SwiftData
import SwiftUI

enum ManualSheetMode: String, CaseIterable, Identifiable {
    case pasteAlert = "paste_alert"
    case quickEntry = "quick_entry"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pasteAlert:
            "Paste Alert"
        case .quickEntry:
            "Quick Entry"
        }
    }
}

struct ManualAlertImportView: View {
    static let sample = "HDFC Bank: Rs.500.00 debited from a/c XXXXXX0000 on 05-08-2026 at Demo Store."

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @Query(sort: \Account.name) private var accounts: [Account]

    @State private var sheetMode: ManualSheetMode
    @State private var sender = "AX-HDFCBK"
    @State private var alertBody = sample
    @State private var pasteChannel: AlertSourceChannel = .sms
    @State private var sourceAppName = ""
    @State private var notificationTitle = ""

    @State private var counterparty = ""
    @State private var amountText = ""
    @State private var currencyCode = PrimaryCurrencySettings.currentCode
    @State private var direction: TransactionDirection = .debit
    @State private var selectedAccountID: UUID?
    @State private var occurredAt = Date.now

    @State private var isImporting = false
    @State private var resultMessage: String?

    init(initialMode: ManualSheetMode = .pasteAlert) {
        _sheetMode = State(initialValue: initialMode)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    modeSwitcher
                    if sheetMode == .pasteAlert {
                        pasteAlertContent
                    } else {
                        quickEntryContent
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .directionBCanvas()
            .navigationTitle(sheetMode == .pasteAlert ? "Import Alert" : "Manual Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if sheetMode == .pasteAlert {
                        Button("Import") {
                            Task { await importAlert() }
                        }
                        .disabled(
                            alertBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting
                        )
                        .accessibilityIdentifier("manual-import-submit")
                    } else {
                        Button("Save") {
                            Task { await saveQuickEntry() }
                        }
                        .disabled(!isQuickEntryValid || isImporting)
                        .accessibilityIdentifier("manual-quick-entry-submit")
                    }
                }
            }
            .alert(
                "Import result",
                isPresented: Binding(
                    get: { resultMessage != nil },
                    set: { if !$0 { resultMessage = nil } }
                )
            ) {
                Button("Done") {
                    resultMessage = nil
                    Task { @MainActor in
                        await Task.yield()
                        dismiss()
                    }
                }
            } message: {
                Text(resultMessage ?? "")
            }
        }
        .interactiveDismissDisabled(isImporting)
        .sensitiveSceneCover()
        .onAppear {
            if selectedAccountID == nil {
                selectedAccountID = accounts.first?.id
            }
        }
    }

    private var modeSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(ManualSheetMode.allCases) { option in
                let isSelected = sheetMode == option
                Button {
                    sheetMode = option
                } label: {
                    Text(option.title)
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(DirectionBColor.surface)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("manual-sheet-mode-\(option.rawValue)")
            }
        }
        .padding(2)
        .directionBRecessed(cornerRadius: DirectionBRadius.chip)
    }

    private var pasteAlertContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("ALERT")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.horizontal, 4)

                VStack(spacing: 0) {
                    HStack(spacing: 2) {
                        ForEach(
                            [AlertSourceChannel.sms, .appNotification, .emailNotification],
                            id: \.rawValue
                        ) { option in
                            let selected = pasteChannel == option
                            Button {
                                pasteChannel = option
                            } label: {
                                Text(option.displayName)
                                    .font(DirectionBFont.monoBadge)
                                    .foregroundStyle(selected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background {
                                        if selected {
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(DirectionBColor.surface)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                    .background(DirectionBColor.surfaceRecessed)

                    DirectionBHairlineRule()

                    if pasteChannel != .sms {
                        TextField("Source app (e.g. Google Pay, Monzo, Chase)", text: $sourceAppName)
                            .autocorrectionDisabled()
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .padding(12)
                            .accessibilityIdentifier("manual-source-app")

                        DirectionBHairlineRule()

                        TextField("Notification title (optional)", text: $notificationTitle)
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .padding(12)
                            .accessibilityIdentifier("manual-notification-title")

                        DirectionBHairlineRule()
                    } else {
                        TextField("Sender (optional)", text: $sender)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .padding(12)
                            .accessibilityIdentifier("manual-sender")

                        DirectionBHairlineRule()
                    }

                    TextEditor(text: $alertBody)
                        .frame(minHeight: 160)
                        .scrollContentBackground(.hidden)
                        .font(DirectionBFont.monoToken)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .padding(8)
                        .accessibilityLabel("Alert body")
                        .accessibilityIdentifier("manual-body")
                }
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)

                Text("Use synthetic data while testing. The full alert is saved locally before parsing.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("WHAT HAPPENS")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.horizontal, 4)

                VStack(alignment: .leading, spacing: 10) {
                    Label("Deterministic transaction check", systemImage: "checkmark.shield")
                    DirectionBHairlineRule()
                    Label("On-device model extraction", systemImage: "apple.intelligence")
                    DirectionBHairlineRule()
                    Label("Evidence validation before save", systemImage: "text.magnifyingglass")
                }
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .directionBCard(padding: 14, cornerRadius: DirectionBRadius.card)
            }
        }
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

                    HStack(spacing: 12) {
                        Text("ACCOUNT")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                        Spacer()
                        Picker("Account", selection: $selectedAccountID) {
                            Text("Cash / Unassigned").tag(nil as UUID?)
                            ForEach(accounts) { account in
                                Text(TransactionAccountFilter.displayLabel(for: account))
                                    .tag(Optional(account.id))
                            }
                        }
                        .pickerStyle(.menu)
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

    private func importAlert() async {
        isImporting = true
        defer { isImporting = false }
        let sessionToken = liveEngine?.beginSession()
        let resolvedApp =
            pasteChannel == .sms
            ? "Pocket Financer"
            : (sourceAppName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "App"
                : sourceAppName.trimmingCharacters(in: .whitespacesAndNewlines))
        let resolvedTitle =
            pasteChannel == .sms
            ? nil
            : (notificationTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil
                : notificationTitle)
        let effectiveChannel: AlertSourceChannel = pasteChannel == .sms ? .manual : pasteChannel

        let task = Task { @MainActor in
            do {
                let service = AlertIngestionService(
                    context: modelContext,
                    liveObserver: liveEngine?.makeIngestionObserver(sessionToken: sessionToken)
                )
                let receipt = try await service.ingest(
                    body: alertBody,
                    title: resolvedTitle,
                    sender: pasteChannel == .sms && !sender.isEmpty ? sender : nil,
                    receivedAt: .now,
                    sourceApplication: resolvedApp,
                    origin: .manual,
                    sourceChannel: effectiveChannel
                )
                resultMessage = receipt.safeDialog
            } catch {
                resultMessage = "The alert could not be saved. Please try again."
            }
        }
        if let sessionToken {
            liveEngine?.registerTask(task, for: sessionToken)
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if let sessionToken {
            liveEngine?.finishSession(sessionToken)
        }
    }

    private func saveQuickEntry() async {
        guard
            let minorUnits = CurrencyFormatter.minorUnits(
                fromMajorUnitText: amountText,
                currencyCode: currencyCode
            )
        else { return }
        isImporting = true
        defer { isImporting = false }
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
            resultMessage = "Could not save manual entry. Please check the fields and try again."
        }
    }
}
