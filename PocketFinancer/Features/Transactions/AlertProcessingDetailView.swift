import Foundation
import SwiftData
import SwiftUI

struct AlertProcessingDetailView: View {
    @Bindable var alert: InboxAlert
    var transaction: Transaction?
    var showReviewLink = true

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Account.createdAt) private var accounts: [Account]
    @Query(sort: \SmsProcessingOperation.createdAt, order: .reverse) private var allSmsOperations:
        [SmsProcessingOperation]
    @Query(sort: \SmsProcessingTraceEvent.sequence) private var allSmsTraceEvents: [SmsProcessingTraceEvent]
    @Query(sort: \SmsReviewCase.updatedAt, order: .reverse) private var allSmsReviewCases: [SmsReviewCase]
    @Query(sort: \SmsSelectorAttempt.startedAt, order: .reverse) private var allSmsSelectorAttempts:
        [SmsSelectorAttempt]
    @Query(sort: \SmsPersistenceDecision.createdAt, order: .reverse) private var allPersistenceDecisions:
        [SmsPersistenceDecision]

    private enum PresentedSheet: Identifiable {
        case review(SmsReviewCase)
        case receipt(Transaction)

        var id: String {
            switch self {
            case .review(let reviewCase):
                "review-\(reviewCase.id.uuidString)"
            case .receipt(let transaction):
                "receipt-\(transaction.id.uuidString)"
            }
        }
    }

    @State private var fetchedTransaction: Transaction?
    @State private var modelDiagnostic: ModelDiagnostic?
    @State private var retrying = false
    @State private var resultMessage: String?
    @State private var presentedSheet: PresentedSheet?

    private var acceptedTransaction: Transaction? {
        transaction ?? fetchedTransaction
    }

    private var acceptedAccount: Account? {
        guard let accountID = acceptedTransaction?.accountID else { return nil }
        return accounts.first { $0.id == accountID }
    }

    private var canRetry: Bool {
        !alert.rawBody.isEmpty
            && (alert.status == .pending || alert.status == .processing || alert.status == .needsReview)
    }

    private var operation: SmsProcessingOperation? {
        allSmsOperations.first { $0.sourceAlertID == alert.id }
    }

    private var traceEvents: [SmsProcessingTraceEvent] {
        guard let operationID = operation?.id else { return [] }
        return allSmsTraceEvents.filter { $0.operationID == operationID }.sorted { $0.sequence < $1.sequence }
    }

    private var reviewCase: SmsReviewCase? {
        allSmsReviewCases.first { $0.sourceAlertID == alert.id }
    }

    private var selectorAttempt: SmsSelectorAttempt? {
        guard let operationID = operation?.id else { return nil }
        return allSmsSelectorAttempts.first { $0.operationID == operationID }
    }

    private var persistenceDecision: SmsPersistenceDecision? {
        guard let operationID = operation?.id else { return nil }
        return allPersistenceDecisions.first { $0.operationID == operationID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                outcomeSection
                reviewSection
                decisionTraceSection
                databaseSection
                sourceEvidenceSection
                technicalAuditSection
                retrySection
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("What Happened")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("processing-trace")
        .task {
            loadLinkedTransaction()
            await loadModelDiagnostic()
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .review(let reviewCase):
                UnifiedGroundedEditorSheet(
                    entryPoint: .review(
                        reviewCase: reviewCase,
                        sourceAlert: alert,
                        onFinished: {
                            presentedSheet = nil
                            dismiss()
                        }
                    )
                )
            case .receipt(let transaction):
                VerifiedLedgerReceiptSheet(transaction: transaction)
            }
        }
        .alert(
            "Pocket Financer",
            isPresented: Binding(
                get: { resultMessage != nil },
                set: { if !$0 { resultMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private var outcomeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionEyebrow("OUTCOME")

            VStack(alignment: .leading, spacing: 12) {
                Label(outcomeTitle, systemImage: outcomeIcon)
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(outcomeColor)

                Text(outcomeDetail)
                    .font(DirectionBFont.body)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)

                if let retentionState = operation?.retentionState ?? alert.rejectionCode {
                    DirectionBHairlineRule()
                    auditRow("Retention state", retentionState, monospaced: true)
                }

                if let transaction = acceptedTransaction {
                    DirectionBHairlineRule()

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(
                            CurrencyFormatter.string(
                                minorUnits: transaction.amountMinorUnits,
                                currencyCode: transaction.currencyCode
                            )
                        )
                        .font(DirectionBFont.tabularMono(.title2, weight: .semibold))
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .directionBSingleLineReadout()

                        Spacer(minLength: 8)

                        Text(transaction.direction.rawValue.capitalized)
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(
                                transaction.direction == .debit
                                    ? DirectionBColor.vermilion
                                    : DirectionBColor.green
                            )
                            .directionBSingleLineReadout()
                    }

                    auditRow("Account", transaction.accountLabel ?? "No account")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .directionBCard(padding: 14, cornerRadius: DirectionBRadius.card)
            .accessibilityIdentifier("review-outcome")
        }
    }

    @ViewBuilder
    private var reviewSection: some View {
        if showReviewLink, let reviewCase, reviewCase.state == .open || reviewCase.state == .draft {
            VStack(alignment: .leading, spacing: 8) {
                sectionEyebrow("ACTION NEEDED")

                Button {
                    presentedSheet = .review(reviewCase)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checklist")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DirectionBColor.vermilion)

                        Text("Review, correct, or reject")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DirectionBColor.vermilion)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
                .accessibilityIdentifier("open-review-correction")
            }
        }

        if let transaction = acceptedTransaction, transaction.reviewState == .needsReview {
            VStack(alignment: .leading, spacing: 8) {
                sectionEyebrow("REVIEW REQUIRED")

                Button {
                    presentedSheet = .receipt(transaction)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DirectionBColor.amber)

                        Text("Review and confirm saved transaction")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DirectionBColor.vermilion)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
                .accessibilityIdentifier("open-transaction-review")

                Text("Confirm the saved transaction values and linked account.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private var decisionTraceSection: some View {
        if let operation {
            VStack(alignment: .leading, spacing: 8) {
                sectionEyebrow("DECISION TRACE")

                VStack(alignment: .leading, spacing: 10) {
                    auditRow("Pipeline contract", operation.contractReleaseID, monospaced: true)
                    DirectionBHairlineRule()
                    auditRow("Operation state", operation.stateRawValue, monospaced: true)

                    if let persistenceDecision {
                        DirectionBHairlineRule()
                        auditRow("Gate result", persistenceDecision.resultRawValue, monospaced: true)
                        DirectionBHairlineRule()
                        auditRow("Primary reason", persistenceDecision.primaryReason, monospaced: true)
                    }

                    if !traceEvents.isEmpty {
                        DirectionBHairlineRule()
                        DecisionTraceTimeline(events: traceEvents)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .directionBCard(padding: 14, cornerRadius: DirectionBRadius.card)

                Text("Stored prefilter, extraction, grounding, duplicate-window, and settlement stages.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var databaseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionEyebrow("EXACT CURRENT DATABASE VALUES")

            VStack(alignment: .leading, spacing: 12) {
                if let transaction = acceptedTransaction {
                    DisclosureGroup("Transaction row") {
                        VStack(alignment: .leading, spacing: 8) {
                            TraceValue("id", transaction.id.uuidString.lowercased())
                            TraceValue("amountMinorUnits", "\(transaction.amountMinorUnits)")
                            TraceValue("currencyCode", transaction.currencyCode)
                            TraceValue("direction", transaction.directionRawValue)
                            TraceValue("counterparty", transaction.merchant)
                            TraceValue("occurredAt", databaseDate(transaction.occurredAt))
                            TraceValue("accountID", uuid(transaction.accountID))
                            TraceValue("accountLabel", transaction.accountLabel ?? "nil")
                            TraceValue("parserName", transaction.parserName)
                            TraceValue("reviewStateRawValue", transaction.reviewStateRawValue)
                            TraceValue("sourceAlertID", transaction.sourceAlertID.uuidString.lowercased())
                            TraceValue("amountEvidenceText", transaction.amountEvidenceText)
                        }
                        .padding(.top, 8)
                    }
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .tint(DirectionBColor.inkPrimary)
                    .accessibilityIdentifier("database-transaction-record")
                } else {
                    Label("No Transaction row was written", systemImage: "nosign")
                        .font(DirectionBFont.body)
                        .foregroundStyle(DirectionBColor.inkMuted)
                }

                if let account = acceptedAccount {
                    DirectionBHairlineRule()
                    DisclosureGroup("Account row") {
                        VStack(alignment: .leading, spacing: 8) {
                            TraceValue("id", account.id.uuidString.lowercased())
                            TraceValue("name", account.name)
                            TraceValue("bank", account.bank)
                            TraceValue("kindRawValue", account.kindRawValue)
                            TraceValue("suffix", account.suffix ?? "nil")
                        }
                        .padding(.top, 8)
                    }
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .tint(DirectionBColor.inkPrimary)
                    .accessibilityIdentifier("database-account-record")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .directionBCard(padding: 14, cornerRadius: DirectionBRadius.card)
        }
    }

    private var sourceEvidenceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionEyebrow("SOURCE EVIDENCE")

            DisclosureGroup("Exact source alert and metadata") {
                VStack(alignment: .leading, spacing: 10) {
                    auditRow("Channel", alert.sourceChannel.displayName)
                    if alert.rawBody.isEmpty {
                        DirectionBHairlineRule()
                        Label(
                            "Body erased into privacy-safe tombstone",
                            systemImage: "eraser.fill"
                        )
                        .font(DirectionBFont.body)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    } else {
                        DirectionBHairlineRule()
                        auditRow("Source app", alert.sourceApplication ?? "Not supplied")
                        DirectionBHairlineRule()
                        auditRow(
                            "Sender",
                            alert.sender.isEmpty ? "Not supplied" : alert.sender,
                            monospaced: !alert.sender.isEmpty
                        )
                        DirectionBHairlineRule()
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Exact alert body")
                                .font(DirectionBFont.monoEyebrow)
                                .foregroundStyle(DirectionBColor.inkMuted)
                            Text(alert.rawBody)
                                .font(DirectionBFont.monoToken)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityIdentifier("source-message-body")
                        }
                    }
                }
                .padding(.top, 8)
            }
            .font(DirectionBFont.bodyMedium)
            .foregroundStyle(DirectionBColor.inkPrimary)
            .tint(DirectionBColor.inkPrimary)
            .directionBCard(padding: 14, cornerRadius: DirectionBRadius.card)

            Text("Local input used for deterministic prefiltering, model extraction, and validation.")
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)
        }
    }

    private var technicalAuditSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionEyebrow("TECHNICAL AUDIT")

            VStack(alignment: .leading, spacing: 12) {
                DisclosureGroup("Current model runtime") {
                    VStack(alignment: .leading, spacing: 8) {
                        TraceValue("Pipeline", SmsContractAssets.releaseID)
                        TraceValue("System model API", FoundationSmsExtractor.systemModelAPIDescription)
                        if let diagnostic = modelDiagnostic {
                            TraceValue("Availability", diagnostic.title)
                            TraceValue(
                                "Checked model locale",
                                "\(diagnostic.localeIdentifier) (supported: \(diagnostic.localeWasSupported))"
                            )
                        } else {
                            TraceValue(
                                "Checked model locale",
                                ModelDiagnostics.modelProcessingLocaleIdentifier
                            )
                        }
                    }
                    .padding(.top, 8)
                }
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .tint(DirectionBColor.inkPrimary)

                DirectionBHairlineRule()

                DisclosureGroup("Extractor attempt") {
                    VStack(alignment: .leading, spacing: 10) {
                        TraceValue("Generation mode", "Direct guided flat schema")
                        TraceValue("Decoding", "Greedy")
                        TraceValue(
                            "Pinned instructions",
                            (try? FoundationSmsExtractor.instructions()) ?? "Unavailable"
                        )
                        if let selectorAttempt {
                            TraceValue("Completion", selectorAttempt.completionRawValue)
                            TraceValue(
                                "Validation result",
                                selectorAttempt.safeErrorCode ?? "Validated"
                            )
                            TraceValue("Stored request", selectorAttempt.requestJSON)
                            if let rawOutput = selectorAttempt.rawOutput {
                                TraceValue("Stored response", rawOutput)
                            }
                        } else {
                            Text("No model attempt was recorded for this alert.")
                                .font(DirectionBFont.caption)
                                .foregroundStyle(DirectionBColor.inkMuted)
                        }
                    }
                    .padding(.top, 8)
                }
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .tint(DirectionBColor.inkPrimary)

                DirectionBHairlineRule()

                DisclosureGroup("What Apple does not expose") {
                    Text(
                        "Token counts, probabilities, KV-cache state, and hidden chain-of-thought "
                            + "are not exposed by the public iOS 26 Foundation Models API."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .tint(DirectionBColor.inkPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .directionBCard(padding: 14, cornerRadius: DirectionBRadius.card)
        }
    }

    @ViewBuilder
    private var retrySection: some View {
        if canRetry {
            Button {
                Task { await retry() }
            } label: {
                Label(
                    retrying ? "Retrying locally…" : "Retry Local Processing",
                    systemImage: "arrow.clockwise"
                )
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.canvas)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    DirectionBColor.inkPrimary,
                    in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(retrying)
            .opacity(retrying ? 0.6 : 1.0)
            .accessibilityIdentifier("retry-alert-processing")
        }
    }

    private func sectionEyebrow(_ title: String) -> some View {
        Text(title)
            .font(DirectionBFont.monoEyebrow)
            .foregroundStyle(DirectionBColor.inkMuted)
            .padding(.horizontal, 4)
    }

    private func auditRow(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)

            Spacer(minLength: 8)

            Text(value)
                .font(monospaced ? DirectionBFont.monoSmall : DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private var outcomeTitle: String {
        if let transaction = acceptedTransaction {
            return transaction.reviewState == .confirmed
                ? "Saved and confirmed"
                : "Saved — confirmation needed"
        }
        switch alert.status {
        case .pending:
            return "Saved for local retry"
        case .processing:
            return "Processing on this iPhone"
        case .needsReview:
            return "Not saved — review needed"
        case .rejected:
            return "Tombstoned — no transaction"
        case .duplicate:
            return "Duplicate — no new transaction"
        case .imported:
            return "Transaction link unavailable"
        }
    }

    private var outcomeDetail: String {
        if acceptedTransaction != nil {
            return "The validated extraction was written to local transaction and account records."
        }
        if let code = alert.lastErrorCode {
            let presentation = AlertProcessingDiagnostics.presentation(for: code)
            return "\(presentation.title): \(presentation.detail)"
        }
        if let code = alert.rejectionCode {
            let presentation = AlertProcessingDiagnostics.presentation(for: code)
            return "\(presentation.title): \(presentation.detail)"
        }
        return "No transaction row is linked to this alert."
    }

    private var outcomeIcon: String {
        if acceptedTransaction != nil {
            return "externaldrive.fill.badge.checkmark"
        }
        switch alert.status {
        case .pending:
            return "clock.fill"
        case .processing:
            return "apple.intelligence"
        case .imported:
            return "checkmark.circle.fill"
        case .needsReview:
            return "exclamationmark.triangle.fill"
        case .rejected:
            return "xmark.shield.fill"
        case .duplicate:
            return "doc.on.doc.fill"
        }
    }

    private var outcomeColor: Color {
        if acceptedTransaction?.reviewState == .confirmed { return DirectionBColor.green }
        if acceptedTransaction != nil { return DirectionBColor.amber }
        switch alert.status {
        case .pending, .processing:
            return DirectionBColor.amber
        case .imported:
            return DirectionBColor.green
        case .rejected, .duplicate:
            return DirectionBColor.inkMuted
        case .needsReview:
            return DirectionBColor.vermilion
        }
    }

    private func loadLinkedTransaction() {
        guard transaction == nil, let transactionID = alert.transactionID else { return }
        let transactions = (try? modelContext.fetch(FetchDescriptor<Transaction>())) ?? []
        fetchedTransaction = transactions.first { $0.id == transactionID }
    }

    private func loadModelDiagnostic() async {
        guard modelDiagnostic == nil else { return }
        let diagnostic = await ModelDiagnostics.loadCurrent()
        guard !Task.isCancelled else { return }
        modelDiagnostic = diagnostic
    }

    private func retry() async {
        retrying = true
        defer { retrying = false }

        do {
            let service = AlertIngestionService(context: modelContext)
            let receipt = try await service.retry(alertID: alert.id)
            loadLinkedTransaction()
            resultMessage = receipt.safeDialog
        } catch {
            resultMessage = "The retry could not be saved locally. The retained alert is unchanged."
        }
    }

    private func uuid(_ value: UUID?) -> String {
        value?.uuidString.lowercased() ?? "nil"
    }

    private func databaseDate(_ value: Date) -> String {
        value.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct TraceValue: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
            Text(value)
                .font(DirectionBFont.monoToken)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
