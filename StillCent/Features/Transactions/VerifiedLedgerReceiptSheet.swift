import Foundation
import SwiftData
import SwiftUI

struct VerifiedLedgerReceiptSheet: View {
    @Bindable var transaction: Transaction
    var isEmbeddedInNavigationStack = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var sourceAlert: InboxAlert?
    @State private var linkedAlerts: [TransactionLinkedAlert] = []
    @State private var isEditing = false
    @State private var showingDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var deletionError: String?

    private static let occurredAtFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd · HH:mm"
        return formatter
    }()

    var body: some View {
        Group {
            if isEditing {
                UnifiedGroundedEditorSheet(
                    entryPoint: .edit(
                        transaction: transaction,
                        sourceAlert: sourceAlert,
                        onCancel: { isEditing = false },
                        onSaved: { isEditing = false }
                    ),
                    isEmbeddedInNavigationStack: isEmbeddedInNavigationStack
                )
            } else if isEmbeddedInNavigationStack {
                receiptContent
            } else {
                NavigationStack {
                    receiptContent
                }
            }
        }
        .sensitiveSceneCover()
        .task(id: transaction.id) {
            loadSourceAlert()
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("verified-ledger-receipt-sheet")
    }

    private var receiptContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heroCard
                metadataCard
                localEvidenceSection
                if let sourceAlert {
                    processingAuditCard(for: sourceAlert)
                }
                deleteButton
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("Receipt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isEmbeddedInNavigationStack {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close Receipt")
                    .accessibilityIdentifier("receipt-close-button")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    isEditing = true
                }
                .accessibilityIdentifier("receipt-edit-button")
            }
        }
        .confirmationDialog(
            "Delete this transaction?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Transaction", role: .destructive) {
                deleteTransaction()
            }
        } message: {
            Text("The original alert stays saved on this iPhone if you want to review it later.")
        }
        .alert(
            "Transaction Not Deleted",
            isPresented: Binding(
                get: { deletionError != nil },
                set: { if !$0 { deletionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deletionError ?? "")
        }
    }

    private var heroCard: some View {
        let isCredit = transaction.direction == .credit
        let signedUnits = isCredit ? Decimal(transaction.amountMinorUnits) : -Decimal(transaction.amountMinorUnits)

        return VStack(spacing: 6) {
            Text(isCredit ? "INFLOW · CREDIT" : "OUTFLOW · DEBIT")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)

            Text(
                CashFlowFormatters.signedAmount(
                    minorUnits: signedUnits,
                    currencyCode: transaction.currencyCode,
                    signed: true
                )
            )
            .font(DirectionBFont.heroFigure)
            .foregroundStyle(isCredit ? DirectionBColor.green : DirectionBColor.inkPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.72)

            Text(transaction.merchant)
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .padding(.top, 2)

            if transaction.reviewState == .needsReview {
                Text("NEEDS CONFIRMATION")
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(DirectionBColor.amber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        DirectionBColor.amberSoft,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .directionBCard(padding: 18, cornerRadius: DirectionBRadius.card)
    }

    private var metadataCard: some View {
        let formattedTimestamp = formattedOccurredAt(transaction.occurredAt)

        return VStack(spacing: 0) {
            metadataRow(
                label: "Account",
                value: transaction.accountLabel ?? "Unassigned",
                valueColor: DirectionBColor.inkPrimary
            )
            DirectionBHairlineRule()
            metadataRow(
                label: "Date & Time",
                value: formattedTimestamp,
                valueColor: DirectionBColor.inkPrimary
            )
            DirectionBHairlineRule()
            metadataRow(
                label: "Captured via",
                value: capturedViaSummary,
                valueColor: isManualEntry ? DirectionBColor.inkPrimary : DirectionBColor.green
            )
        }
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
    }

    private var isManualEntry: Bool {
        let primaryChannel =
            linkedAlerts.first(where: \.isPrimary)?.sourceChannel
            ?? linkedAlerts.first?.sourceChannel
            ?? sourceAlert?.sourceChannel
        return primaryChannel == .manual || transaction.parserName == "manual_entry"
    }

    private var capturedViaSummary: String {
        let primaryLinked = linkedAlerts.first(where: \.isPrimary) ?? linkedAlerts.first
        let channel: AlertSourceChannel = {
            if let linkedChannel = primaryLinked?.sourceChannel {
                return linkedChannel
            }
            if let alertChannel = sourceAlert?.sourceChannel {
                return alertChannel
            }
            if transaction.parserName == "manual_entry" {
                return .manual
            }
            if transaction.parserName == "apple_wallet_deterministic" {
                return .walletTap
            }
            return .sms
        }()

        let rawApp = primaryLinked?.sourceApplication ?? sourceAlert?.sourceApplication ?? ""
        let trimmedApp = rawApp.trimmingCharacters(in: .whitespacesAndNewlines)

        let baseLabel: String
        switch channel {
        case .walletTap:
            baseLabel = "Apple Pay"
        case .appNotification:
            baseLabel = trimmedApp.isEmpty ? "App Notification" : "\(trimmedApp) Notification"
        case .emailNotification:
            baseLabel = trimmedApp.isEmpty ? "Email Alert" : "\(trimmedApp) Email"
        case .sms:
            baseLabel = "Bank SMS"
        case .manual:
            baseLabel = "Manual entry"
        }

        if linkedAlerts.count > 1 {
            let suffix = transaction.isEdited ? " · Edited" : ""
            return "\(baseLabel) +\(linkedAlerts.count - 1)\(suffix)"
        }
        if transaction.isEdited {
            return "\(baseLabel) · Edited"
        }
        if channel == .manual {
            return baseLabel
        }
        return "\(baseLabel) · On-device"
    }

    private func processingAuditCard(for alert: InboxAlert) -> some View {
        NavigationLink {
            AlertProcessingDetailView(alert: alert, transaction: transaction)
        } label: {
            HStack(spacing: 8) {
                Text("Processing & Audit Details")
                    .font(DirectionBFont.caption.weight(.medium))
                    .foregroundStyle(DirectionBColor.inkMuted)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
        .accessibilityIdentifier("open-processing-details")
    }

    private func metadataRow(label: String, value: String, valueColor: Color) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
            Spacer(minLength: 8)
            Text(value)
                .font(DirectionBFont.monoSmall)
                .foregroundStyle(valueColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var localEvidenceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let count = linkedAlerts.count
            Text(
                count > 1
                    ? "ORIGINAL ALERTS (\(count))"
                    : "ORIGINAL ALERT"
            )
            .font(DirectionBFont.monoEyebrow)
            .foregroundStyle(DirectionBColor.inkMuted)
            .padding(.horizontal, 2)

            if !linkedAlerts.isEmpty {
                ForEach(linkedAlerts, id: \.id) { linked in
                    evidenceCard(
                        channel: linked.sourceChannel,
                        sourceApplication: linked.sourceApplication,
                        sender: linked.sender,
                        receivedAt: linked.receivedAt,
                        rawBody: linked.rawBody,
                        isPrimary: linked.isPrimary
                    )
                }
            } else {
                evidenceCard(
                    channel: sourceAlert?.sourceChannel ?? .sms,
                    sourceApplication: sourceAlert?.sourceApplication,
                    sender: sourceAlert?.sender ?? "",
                    receivedAt: sourceAlert?.receivedAt ?? transaction.occurredAt,
                    rawBody: sourceAlert?.rawBody ?? "",
                    isPrimary: true
                )
            }
        }
        .accessibilityIdentifier("receipt-local-evidence-card")
    }

    private func evidenceCard(
        channel: AlertSourceChannel,
        sourceApplication: String?,
        sender: String,
        receivedAt: Date,
        rawBody: String,
        isPrimary: Bool
    ) -> some View {
        let trimmedSender = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedApp = sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let originText = !trimmedApp.isEmpty ? trimmedApp : trimmedSender

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Label(channel.displayName, systemImage: channel.systemImage)
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(isPrimary ? DirectionBColor.inkPrimary : DirectionBColor.green)

                if !originText.isEmpty && originText != channel.displayName {
                    Text("· \(originText)")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text(formattedOccurredAt(receivedAt))
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .directionBSingleLineReadout()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(DirectionBColor.surfaceRecessed)

            DirectionBHairlineRule()

            Text(emptyBodyPlaceholder(for: channel, rawBody: rawBody))
                .font(DirectionBFont.monoToken)
                .foregroundStyle(rawBody.isEmpty ? DirectionBColor.inkMuted : DirectionBColor.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
    }

    private func emptyBodyPlaceholder(for channel: AlertSourceChannel, rawBody: String) -> String {
        guard rawBody.isEmpty else { return rawBody }
        if channel == .manual || transaction.parserName == "manual_entry" {
            return "Added manually — no original alert."
        }
        return "Original alert text is unavailable."
    }

    private var deleteButton: some View {
        Button {
            showingDeleteConfirmation = true
        } label: {
            Text("Delete Transaction")
                .font(DirectionBFont.caption.weight(.medium))
                .foregroundStyle(DirectionBColor.vermilion)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
        }
        .buttonStyle(.plain)
        .disabled(isDeleting)
        .accessibilityIdentifier("delete-transaction-button")
    }

    private func loadSourceAlert() {
        let sourceAlertID = transaction.sourceAlertID
        var descriptor = FetchDescriptor<InboxAlert>(predicate: #Predicate { $0.id == sourceAlertID })
        descriptor.fetchLimit = 1
        sourceAlert = try? modelContext.fetch(descriptor).first

        let txID = transaction.id
        let linkedDescriptor = FetchDescriptor<TransactionLinkedAlert>(
            predicate: #Predicate { $0.transactionID == txID },
            sortBy: [SortDescriptor(\.receivedAt)]
        )
        linkedAlerts = (try? modelContext.fetch(linkedDescriptor)) ?? []
    }

    private func deleteTransaction() {
        guard !isDeleting else { return }
        isDeleting = true
        let transactionID = transaction.id
        let container = modelContext.container
        Task { @MainActor in
            defer { isDeleting = false }
            do {
                _ = try await SmsProcessingStore.shared(for: container)
                    .deleteTransaction(transactionID: transactionID)
                dismiss()
            } catch {
                deletionError = "The change could not be saved. Your transaction is still available."
            }
        }
    }

    private func formattedOccurredAt(_ date: Date) -> String {
        Self.occurredAtFormatter.string(from: date)
    }
}
