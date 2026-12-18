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

    private var activeOpenReviewCase: SmsReviewCase? {
        guard showReviewLink, let reviewCase, reviewCase.state == .open || reviewCase.state == .draft else {
            return nil
        }
        return reviewCase
    }

    private var hasContextualActions: Bool {
        activeOpenReviewCase != nil
            || acceptedTransaction?.reviewState == .needsReview
            || canRetry
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                outcomeSummaryCard
                auditInspectorSection

                Text("All processing, verification, and storage happen privately on this iPhone.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.horizontal, 4)
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("Processing Details")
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
            "StillCent",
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

    private var outcomeSummaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: outcomeIcon)
                    .font(.system(size: 11, weight: .semibold))
                Text(outcomeBadgeTitle)
                    .font(DirectionBFont.monoBadge)
            }
            .foregroundStyle(outcomeColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                outcomeSoftColor,
                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(outcomeHeadline)
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)

                Text(outcomeDetail)
                    .font(DirectionBFont.body)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let transaction = acceptedTransaction {
                let isCredit = transaction.direction == .credit
                let signedUnits =
                    isCredit
                    ? Decimal(transaction.amountMinorUnits)
                    : -Decimal(transaction.amountMinorUnits)

                DirectionBHairlineRule()

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(
                            CashFlowFormatters.signedAmount(
                                minorUnits: signedUnits,
                                currencyCode: transaction.currencyCode,
                                signed: true
                            )
                        )
                        .font(DirectionBFont.tabularMono(.title2, weight: .semibold))
                        .foregroundStyle(isCredit ? DirectionBColor.green : DirectionBColor.inkPrimary)
                        .directionBSingleLineReadout()

                        Spacer(minLength: 8)

                        Text(isCredit ? "INFLOW" : "OUTFLOW")
                            .font(DirectionBFont.monoBadge)
                            .foregroundStyle(isCredit ? DirectionBColor.green : DirectionBColor.inkMuted)
                            .directionBSingleLineReadout()
                    }

                    auditRow("Counterparty", transaction.merchant)
                    auditRow("Account", transaction.accountLabel ?? "Unassigned")
                }
            }

            if hasContextualActions {
                DirectionBHairlineRule()
                contextualActionsStack
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
        .accessibilityIdentifier("review-outcome")
    }

    private var contextualActionsStack: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reviewCase = activeOpenReviewCase {
                Button {
                    presentedSheet = .review(reviewCase)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checklist")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Confirm or Dismiss Alert")
                            .font(DirectionBFont.bodyMedium)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(DirectionBColor.canvas)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        DirectionBColor.inkPrimary,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("open-review-correction")
            }

            if let transaction = acceptedTransaction, transaction.reviewState == .needsReview {
                Button {
                    presentedSheet = .receipt(transaction)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Review & Confirm Transaction")
                            .font(DirectionBFont.bodyMedium)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(DirectionBColor.canvas)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        DirectionBColor.inkPrimary,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("open-transaction-review")
            }

            if canRetry {
                let isPrimaryStyle = activeOpenReviewCase == nil && acceptedTransaction?.reviewState != .needsReview
                Button {
                    Task { await retry() }
                } label: {
                    Label(
                        retrying ? "Retrying locally…" : "Retry Processing",
                        systemImage: "arrow.clockwise"
                    )
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(isPrimaryStyle ? DirectionBColor.canvas : DirectionBColor.inkPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        isPrimaryStyle ? DirectionBColor.inkPrimary : DirectionBColor.surfaceRecessed,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                    )
                    .overlay {
                        if !isPrimaryStyle {
                            RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(retrying)
                .opacity(retrying ? 0.6 : 1.0)
                .accessibilityIdentifier("retry-alert-processing")
            }
        }
    }

    private var auditInspectorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionEyebrow("AUDIT INSPECTOR")

            VStack(alignment: .leading, spacing: 0) {
                inspectorDisclosure("Decision Trace") {
                    decisionTraceContent
                }

                DirectionBHairlineRule()

                inspectorDisclosure("Extractor Request & Response") {
                    extractorContent
                }

                DirectionBHairlineRule()

                inspectorDisclosure("Source Metadata") {
                    sourceMetadataContent
                }

                DirectionBHairlineRule()

                inspectorDisclosure("Database Record Values") {
                    databaseValuesContent
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
    }

    private func inspectorDisclosure<Content: View>(
        _ title: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                DirectionBHairlineRule()
                content()
            }
            .padding(.top, 10)
        } label: {
            Text(title)
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)
        }
        .tint(DirectionBColor.inkMuted)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var decisionTraceContent: some View {
        if let operation {
            VStack(alignment: .leading, spacing: 10) {
                auditRow("Contract", operation.contractReleaseID, monospaced: true)
                auditRow("Operation state", operation.stateRawValue, monospaced: true)

                if let persistenceDecision {
                    auditRow("Gate result", persistenceDecision.resultRawValue, monospaced: true)
                    auditRow("Primary reason", persistenceDecision.primaryReason, monospaced: true)
                }

                if let retentionState = operation.retentionState ?? alert.rejectionCode {
                    auditRow("Retention state", retentionState, monospaced: true)
                }

                if !traceEvents.isEmpty {
                    DirectionBHairlineRule()
                    DecisionTraceTimeline(events: traceEvents)
                }
            }
        } else {
            Text("No decision trace was recorded for this alert.")
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
        }
    }

    private var extractorContent: some View {
        VStack(alignment: .leading, spacing: 10) {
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
            TraceValue("Generation mode", "Direct guided flat schema · Greedy")

            DirectionBHairlineRule()

            if let selectorAttempt {
                TraceValue("Completion", selectorAttempt.completionRawValue)
                TraceValue(
                    "Validation result",
                    selectorAttempt.safeErrorCode ?? "Validated"
                )
                TraceCodeBlock("Stored request", selectorAttempt.requestJSON)
                if let rawOutput = selectorAttempt.rawOutput {
                    TraceCodeBlock("Stored response", rawOutput)
                }
            } else {
                Text("No on-device model extraction attempt was recorded for this alert.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }

            DirectionBHairlineRule()

            DisclosureGroup {
                Text((try? FoundationSmsExtractor.instructions()) ?? "Unavailable")
                    .font(DirectionBFont.monoToken)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                    .padding(.top, 6)
            } label: {
                Text("Pinned instructions")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
            .tint(DirectionBColor.inkMuted)
        }
    }

    private var sourceMetadataContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            auditRow("Channel", alert.sourceChannel.displayName)
            auditRow("Received", databaseDate(alert.receivedAt), monospaced: true)

            if alert.rawBody.isEmpty {
                DirectionBHairlineRule()
                Label(
                    alert.sourceChannel == .manual
                        ? "Manual entry — no original alert body"
                        : "Original alert text cleared for privacy",
                    systemImage: alert.sourceChannel == .manual ? "square.and.pencil" : "checkmark.shield"
                )
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
            } else {
                auditRow("Source app", alert.sourceApplication ?? "Not supplied")
                auditRow(
                    "Sender",
                    alert.sender.isEmpty ? "Not supplied" : alert.sender,
                    monospaced: !alert.sender.isEmpty
                )
                DirectionBHairlineRule()
                VStack(alignment: .leading, spacing: 6) {
                    Text("ORIGINAL ALERT BODY")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                    Text(alert.rawBody)
                        .font(DirectionBFont.monoToken)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                        .accessibilityIdentifier("source-message-body")
                }
            }
        }
    }

    private var databaseValuesContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let transaction = acceptedTransaction {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TRANSACTION ROW")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)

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
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("database-transaction-record")
            } else {
                Label("No transaction record was saved", systemImage: "nosign")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }

            if let account = acceptedAccount {
                DirectionBHairlineRule()
                VStack(alignment: .leading, spacing: 8) {
                    Text("ACCOUNT ROW")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)

                    TraceValue("id", account.id.uuidString.lowercased())
                    TraceValue("name", account.name)
                    TraceValue("bank", account.bank)
                    TraceValue("kindRawValue", account.kindRawValue)
                    TraceValue("suffix", account.suffix ?? "nil")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("database-account-record")
            }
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

    private var outcomeBadgeTitle: String {
        if let transaction = acceptedTransaction {
            return transaction.reviewState == .confirmed
                ? "SAVED & CONFIRMED"
                : "NEEDS CONFIRMATION"
        }
        switch alert.status {
        case .pending:
            return "WAITING TO PROCESS"
        case .processing:
            return "PROCESSING"
        case .needsReview:
            return "NEEDS CONFIRMATION"
        case .rejected:
            return "NOT A TRANSACTION"
        case .duplicate:
            return "DUPLICATE MERGED"
        case .imported:
            return "PROCESSED"
        }
    }

    private var outcomeHeadline: String {
        if let transaction = acceptedTransaction {
            return transaction.reviewState == .confirmed
                ? "Saved to your ledger"
                : "Saved — confirmation needed"
        }
        switch alert.status {
        case .pending:
            return "Waiting to process on this iPhone"
        case .processing:
            return "Reading alert on this iPhone"
        case .needsReview:
            return "Waiting for your confirmation"
        case .rejected:
            return "Skipped — not a transaction"
        case .duplicate:
            return "Merged as a duplicate"
        case .imported:
            return "Alert processed"
        }
    }

    private var outcomeDetail: String {
        if let transaction = acceptedTransaction {
            if transaction.parserName == "manual_entry" {
                return "Added directly to your local ledger on this iPhone."
            }
            return transaction.reviewState == .confirmed
                ? "Verified on this iPhone and saved to your local ledger."
                : "Saved locally, waiting for you to double-check the details."
        }
        if let code = alert.lastErrorCode {
            let presentation = AlertProcessingDiagnostics.presentation(for: code)
            return "\(presentation.title). \(presentation.detail)"
        }
        if let code = alert.rejectionCode {
            let presentation = AlertProcessingDiagnostics.presentation(for: code)
            return "\(presentation.title). \(presentation.detail)"
        }
        switch alert.status {
        case .duplicate:
            return "Matched an existing transaction, so no duplicate entry was created."
        case .rejected:
            return "This alert did not describe a completed transaction, and its text was cleared for privacy."
        case .pending:
            return "Saved privately on this iPhone and ready to process."
        default:
            return "No transaction is currently linked to this alert."
        }
    }

    private var outcomeIcon: String {
        if let transaction = acceptedTransaction {
            return transaction.reviewState == .confirmed
                ? "checkmark.circle.fill"
                : "exclamationmark.circle.fill"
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

    private var outcomeSoftColor: Color {
        if acceptedTransaction?.reviewState == .confirmed { return DirectionBColor.greenSoft }
        if acceptedTransaction != nil { return DirectionBColor.amberSoft }
        switch alert.status {
        case .pending, .processing:
            return DirectionBColor.amberSoft
        case .imported:
            return DirectionBColor.greenSoft
        case .rejected, .duplicate:
            return DirectionBColor.surfaceRecessed
        case .needsReview:
            return DirectionBColor.vermilionSoft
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
            resultMessage = "The retry could not be saved locally. Your saved alert is unchanged."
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

private struct TraceCodeBlock: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
            Text(value)
                .font(DirectionBFont.monoToken)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .directionBRecessed(cornerRadius: DirectionBRadius.chip)
        }
    }
}
