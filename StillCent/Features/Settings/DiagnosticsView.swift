import Foundation
import SwiftData
import SwiftUI

struct DiagnosticsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @AppStorage(ExtractionValidationSettings.strictSpanCoordinatesKey)
    private var strictSpanCoordinates = ExtractionValidationSettings.defaultStrictSpanCoordinates
    @PrimaryCurrencyState private var primaryCurrencyState
    @Query private var alerts: [InboxAlert]
    @State private var retrying = false
    @State private var resultMessage: String?

    private var diagnostics: StorageDiagnostic {
        StorageDiagnostic.from(statuses: alerts.map(\.status))
    }

    private var retryEligibleCount: Int {
        diagnostics.pending + diagnostics.needsReview
    }

    private var isRetryDisabled: Bool {
        retrying || retryEligibleCount == 0 || (liveEngine?.isActive ?? false)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                onDeviceAISection
                localInboxCountersSection
                recoverySection
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .directionBCanvas()
        .navigationTitle("Diagnostics & Processing")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("diagnostics-view")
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

    private var onDeviceAISection: some View {
        sectionCard("ON-DEVICE AI") {
            VStack(spacing: 0) {
                CurrentModelStatusView()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)

                DirectionBHairlineRule()

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Strict span coordinate check")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(
                            "When off, extracted evidence text is verified verbatim without requiring "
                                + "exact model offsets."
                        )
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Toggle("Strict span coordinate check", isOn: $strictSpanCoordinates)
                        .labelsHidden()
                        .tint(DirectionBColor.vermilion)
                        .accessibilityIdentifier("settings-strict-span-coordinates")
                }
                .padding(14)
            }
        }
    }

    private var localInboxCountersSection: some View {
        sectionCard("LOCAL INBOX COUNTERS") {
            VStack(spacing: 0) {
                DiagnosticCounterRow(
                    title: "Waiting",
                    value: diagnostics.pending,
                    color: DirectionBColor.inkPrimary
                )
                DirectionBHairlineRule()
                DiagnosticCounterRow(
                    title: "Needs confirmation",
                    value: diagnostics.needsReview,
                    color: DirectionBColor.vermilion
                )
                DirectionBHairlineRule()
                DiagnosticCounterRow(
                    title: "Imported",
                    value: diagnostics.imported,
                    color: DirectionBColor.green
                )
                DirectionBHairlineRule()
                DiagnosticCounterRow(
                    title: "Cleared non-transactions",
                    value: diagnostics.rejected,
                    color: DirectionBColor.inkMuted
                )
                DirectionBHairlineRule()
                DiagnosticCounterRow(
                    title: "Duplicates merged",
                    value: diagnostics.duplicates,
                    color: DirectionBColor.inkMuted
                )
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("diagnostics-inbox-counters")
        }
    }

    private var recoverySection: some View {
        sectionCard("RECOVERY") {
            Button {
                Task { await retrySavedAlerts() }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Retry Saved Alerts")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(
                            retryEligibleCount > 0
                                ? "Re-run on-device extraction on \(retryEligibleCount) saved "
                                    + "alert\(retryEligibleCount == 1 ? "" : "s")"
                                : "No waiting or pending alerts to retry"
                        )
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(retrying ? "Retrying…" : "Retry")
                        .font(DirectionBFont.monoSmall)
                        .foregroundStyle(DirectionBColor.vermilion)
                        .directionBSingleLineReadout()
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isRetryDisabled)
            .opacity(isRetryDisabled ? 0.5 : 1.0)
            .accessibilityIdentifier("retry-saved-alerts")
        }
    }

    private func sectionCard<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
    }

    private func retrySavedAlerts() async {
        guard primaryCurrencyState.confirmedCode != nil else {
            resultMessage = "Confirm a primary currency before processing saved alerts."
            return
        }
        retrying = true
        defer { retrying = false }
        let before = LocalDataService(context: modelContext).diagnostics()
        let sessionToken = liveEngine?.beginSession()
        let retriedCount = DiagnosticsRetryCountBox()
        let task = Task { @MainActor in
            let service = AlertIngestionService(
                context: modelContext,
                liveObserver: liveEngine?.makeIngestionObserver(sessionToken: sessionToken)
            )
            retriedCount.value = await service.processPending(limit: 20, includeNeedsReview: true)
        }
        if let sessionToken {
            liveEngine?.registerTask(task, for: sessionToken)
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        let retried = retriedCount.value
        if let sessionToken {
            liveEngine?.finishSession(sessionToken)
        }
        let after = LocalDataService(context: modelContext).diagnostics()
        resultMessage = Self.retryStatusMessage(retried: retried, before: before, after: after)
        await DailySyncNotificationManager.refreshDailySchedule(
            pendingCount: AlertIngestionService.pendingAlertCount(in: modelContext)
        )
    }

    nonisolated static func retryStatusMessage(
        retried: Int,
        before: StorageDiagnostic,
        after: StorageDiagnostic
    ) -> String {
        guard retried > 0 else {
            return "No saved alerts could be retried right now. "
                + "Check the on-device model status or review them directly in Transactions."
        }
        var parts = ["Retried \(retried) saved alert\(retried == 1 ? "" : "s") locally."]
        let newlyImported = max(0, after.imported - before.imported)
        let newlyRejected = max(0, after.rejected - before.rejected)
        if newlyImported > 0 {
            parts.append("\(newlyImported) imported.")
        }
        if newlyRejected > 0 {
            let noun = newlyRejected == 1 ? "non-transaction" : "non-transactions"
            parts.append("\(newlyRejected) cleared as \(noun).")
        }
        if after.needsReview > 0 {
            let verb = after.needsReview == 1 ? "needs" : "need"
            parts.append("\(after.needsReview) still \(verb) review.")
        }
        return parts.joined(separator: " ")
    }
}

private final class DiagnosticsRetryCountBox {
    var value = 0
}

private struct DiagnosticCounterRow: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        HStack {
            Text(title)
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
            Spacer(minLength: 8)
            Text(value, format: .number)
                .font(DirectionBFont.monoSmall)
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
