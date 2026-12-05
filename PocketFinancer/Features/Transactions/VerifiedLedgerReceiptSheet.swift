import Foundation
import SwiftData
import SwiftUI

struct VerifiedLedgerReceiptSheet: View {
    @Bindable var transaction: Transaction
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var sourceAlert: InboxAlert?
    @State private var isEditing = false
    @State private var showingDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var deletionError: String?

    var body: some View {
        Group {
            if isEditing {
                UnifiedGroundedEditorSheet(
                    entryPoint: .edit(
                        transaction: transaction,
                        sourceAlert: sourceAlert,
                        onCancel: { isEditing = false },
                        onSaved: { isEditing = false }
                    )
                )
            } else {
                NavigationStack {
                    VStack(spacing: 0) {
                        headerBar
                        DirectionBHairlineRule()

                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                heroCard
                                metadataCard
                                localEvidenceSection
                                deleteButton
                            }
                            .padding(16)
                        }
                    }
                    .directionBCanvas()
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    .confirmationDialog(
                        "Delete this transaction?",
                        isPresented: $showingDeleteConfirmation,
                        titleVisibility: .visible
                    ) {
                        Button("Delete Transaction", role: .destructive) {
                            deleteTransaction()
                        }
                    } message: {
                        Text("Its source alert remains locally available for review.")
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
            }
        }
        .task(id: transaction.id) {
            loadSourceAlert()
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("verified-ledger-receipt-sheet")
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text("VERIFIED LEDGER RECEIPT")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                isEditing = true
            } label: {
                Text("Edit")
                    .font(DirectionBFont.caption.weight(.medium))
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(
                        DirectionBColor.surface,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("receipt-edit-button")

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .frame(width: 32, height: 32)
                    .background(
                        DirectionBColor.surface,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Receipt")
            .accessibilityIdentifier("receipt-close-button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var heroCard: some View {
        let isCredit = transaction.direction == .credit
        let signedUnits = isCredit ? Decimal(transaction.amountMinorUnits) : -Decimal(transaction.amountMinorUnits)

        return VStack(spacing: 6) {
            Text(isCredit ? "CREDIT · INFLOW" : "DEBIT · OUTFLOW")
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
        }
        .frame(maxWidth: .infinity)
        .directionBCard(padding: 18, cornerRadius: DirectionBRadius.card)
    }

    private var metadataCard: some View {
        let formattedTimestamp = formattedOccurredAt(transaction.occurredAt)
        let auditText =
            transaction.isEdited
            ? "Edited · Grounded audit"
            : "\(transaction.parserName) · On-device"

        return VStack(spacing: 0) {
            metadataRow(
                label: "Account",
                value: transaction.accountLabel ?? "Unassigned",
                valueColor: DirectionBColor.inkPrimary
            )
            DirectionBHairlineRule()
            metadataRow(
                label: "Timestamp",
                value: formattedTimestamp,
                valueColor: DirectionBColor.inkPrimary
            )
            DirectionBHairlineRule()
            metadataRow(
                label: "Extraction",
                value: auditText,
                valueColor: DirectionBColor.green
            )

            if let sourceAlert {
                DirectionBHairlineRule()
                NavigationLink {
                    AlertProcessingDetailView(alert: sourceAlert, transaction: transaction)
                } label: {
                    HStack(spacing: 8) {
                        Text("Audit Trail")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                        Spacer(minLength: 8)
                        HStack(spacing: 4) {
                            Text("Processing details")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.vermilion)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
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
        let trimmedSender = sourceAlert?.sender.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawBody = sourceAlert?.rawBody ?? ""

        return VStack(alignment: .leading, spacing: 6) {
            Text("SOURCE ALERT · LOCAL EVIDENCE")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 2)

            VStack(alignment: .leading, spacing: 0) {
                if !trimmedSender.isEmpty {
                    HStack {
                        Text("from")
                            .foregroundStyle(DirectionBColor.inkMuted)
                        Spacer(minLength: 8)
                        Text(trimmedSender)
                            .fontWeight(.semibold)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                    }
                    .font(DirectionBFont.monoEyebrow)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(DirectionBColor.surfaceRecessed)

                    DirectionBHairlineRule()
                }

                Text(rawBody.isEmpty ? "Source alert evidence is unavailable." : rawBody)
                    .font(DirectionBFont.monoToken)
                    .foregroundStyle(rawBody.isEmpty ? DirectionBColor.inkMuted : DirectionBColor.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
        .accessibilityIdentifier("receipt-local-evidence-card")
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
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd · HH:mm"
        return formatter.string(from: date)
    }
}
