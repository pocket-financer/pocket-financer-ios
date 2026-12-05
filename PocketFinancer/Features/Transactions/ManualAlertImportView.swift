import SwiftData
import SwiftUI

struct ManualAlertImportView: View {
    static let sample = "HDFC Bank: Rs.500.00 debited from a/c XXXXXX0000 on 05-08-2026 at Demo Store."

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @State private var sender = "AX-HDFCBK"
    @State private var alertBody = sample
    @State private var isImporting = false
    @State private var resultMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ALERT")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            TextField("Sender (optional)", text: $sender)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .font(DirectionBFont.monoSmall)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                                .padding(12)
                                .accessibilityIdentifier("manual-sender")

                            DirectionBHairlineRule()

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
                .padding(16)
            }
            .directionBCanvas()
            .navigationTitle("Import Alert")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        Task { await importAlert() }
                    }
                    .disabled(alertBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting)
                    .accessibilityIdentifier("manual-import-submit")
                }
            }
            .alert(
                "Import result",
                isPresented: Binding(
                    get: { resultMessage != nil },
                    set: { if !$0 { resultMessage = nil } }
                )
            ) {
                Button("Done") { dismiss() }
            } message: {
                Text(resultMessage ?? "")
            }
        }
        .interactiveDismissDisabled(isImporting)
        .sensitiveSceneCover()
    }

    private func importAlert() async {
        isImporting = true
        defer { isImporting = false }
        let sessionToken = liveEngine?.beginSession()
        let task = Task { @MainActor in
            do {
                let service = AlertIngestionService(
                    context: modelContext,
                    liveObserver: liveEngine?.makeIngestionObserver(sessionToken: sessionToken)
                )
                let receipt = try await service.ingest(
                    body: alertBody,
                    sender: sender.isEmpty ? nil : sender,
                    receivedAt: .now,
                    sourceApplication: "Pocket Financer",
                    origin: .manual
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
}
