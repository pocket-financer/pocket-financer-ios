import SwiftUI

struct PulsingVermilionDot: View {
    let size: CGFloat
    @State private var isPulsing = false

    init(size: CGFloat = 8) {
        self.size = size
    }

    var body: some View {
        Circle()
            .fill(DirectionBColor.vermilion)
            .frame(width: size, height: size)
            .scaleEffect(isPulsing ? 0.82 : 1.0)
            .opacity(isPulsing ? 0.4 : 1.0)
            .animation(
                .easeInOut(duration: 0.7).repeatForever(autoreverses: true),
                value: isPulsing
            )
            .onAppear {
                isPulsing = true
            }
            .accessibilityHidden(true)
    }
}

struct LiveEngineInspectorSheet: View {
    @Bindable var liveEngine: LiveEngineCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    statusHeaderRow

                    if let active = liveEngine.activeAlert {
                        progressSummaryCard(active)
                        sourceAlertCard(active)
                        pipelineCard(activeStage: active.stage)
                        stopButton
                    } else {
                        idleCard
                    }
                }
                .padding(16)
            }
            .directionBCanvas()
            .navigationTitle("Syncing Alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        liveEngine.dismissInspector()
                        dismiss()
                    }
                    .accessibilityLabel("Close Syncing Alerts")
                    .accessibilityIdentifier("live-engine-close-button")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sensitiveSceneCover()
        .accessibilityIdentifier("live-engine-inspector-sheet")
    }

    private var statusHeaderRow: some View {
        HStack(spacing: 8) {
            if liveEngine.isActive {
                PulsingVermilionDot(size: 8)
            } else {
                Circle()
                    .fill(DirectionBColor.inkMuted)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }

            Text("ON-DEVICE · APPLE INTELLIGENCE")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
        }
        .padding(.horizontal, 2)
    }

    private func progressSummaryCard(_ active: LiveEngineActiveAlert) -> some View {
        let total = max(1, active.alertTotal)
        let currentIndex = min(max(1, active.alertIndex), total)
        let stageFraction = (Double(active.stage.rawValue) + 0.5) / Double(LiveEngineStage.allCases.count)
        let progress = min(1.0, max(0.05, (Double(currentIndex - 1) + stageFraction) / Double(total)))
        let percent = Int((progress * 100).rounded())

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Reading alert \(currentIndex) of \(total)")
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text("\(percent)%")
                    .font(DirectionBFont.monoSmall)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .directionBSingleLineReadout()
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(DirectionBColor.surfaceRecessed)
                    Capsule()
                        .fill(DirectionBColor.vermilion)
                        .frame(width: max(proxy.size.width * 0.06, proxy.size.width * progress))
                }
            }
            .frame(height: 6)

            Text(currentStepDescription(for: active.stage))
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBCard(padding: 14, cornerRadius: DirectionBRadius.row)
    }

    private func sourceAlertCard(_ active: LiveEngineActiveAlert) -> some View {
        let senderHeader = active.provenanceLabel.uppercased()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(senderHeader)
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text("ALERT \(active.alertIndex)/\(active.alertTotal)")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .directionBSingleLineReadout()
            }

            Text(active.body)
                .font(DirectionBFont.monoToken)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
    }

    private func pipelineCard(activeStage: LiveEngineStage) -> some View {
        VStack(spacing: 0) {
            ForEach(LiveEngineStage.allCases, id: \.rawValue) { stage in
                let status = stageStatus(stage: stage, activeStage: activeStage)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stageTitle(for: stage))
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(stageDetail(for: stage))
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }

                    Spacer(minLength: 8)

                    Text(status.label)
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(status.color)
                        .directionBSingleLineReadout()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                if stage != LiveEngineStage.allCases.last {
                    DirectionBHairlineRule()
                }
            }
        }
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
    }

    private var stopButton: some View {
        Button {
            liveEngine.stopActiveProcessing()
        } label: {
            Text(liveEngine.isStopping ? "Stopping Sync…" : "Stop Sync")
                .font(DirectionBFont.monoSmall)
                .foregroundStyle(DirectionBColor.vermilion)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    DirectionBColor.surface,
                    in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                )
        }
        .buttonStyle(.plain)
        .disabled(liveEngine.isStopping)
        .opacity(liveEngine.isStopping ? 0.6 : 1.0)
        .accessibilityIdentifier("live-engine-stop-button")
    }

    private var idleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sync Complete")
                .font(DirectionBFont.cardTitle)
                .foregroundStyle(DirectionBColor.inkPrimary)
            Text("All saved alerts have finished processing on this iPhone.")
                .font(DirectionBFont.body)
                .foregroundStyle(DirectionBColor.inkMuted)
            Button {
                liveEngine.dismissInspector()
                dismiss()
            } label: {
                Text("Done")
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        DirectionBColor.inkPrimary,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
    }

    private func stageTitle(for stage: LiveEngineStage) -> String {
        switch stage {
        case .prefilter:
            "1 · Prefilter"
        case .localContext:
            "2 · Local Extraction"
        case .groundedSelection:
            "3 · Verification"
        case .encryptedPersistence:
            "4 · Encrypted Save"
        }
    }

    private func stageDetail(for stage: LiveEngineStage) -> String {
        switch stage {
        case .prefilter:
            "Checking message format and payment signals"
        case .localContext:
            "Reading amount, counterparty, and account with Apple Intelligence"
        case .groundedSelection:
            "Checking extracted details against the original alert"
        case .encryptedPersistence:
            "Saving securely to your local ledger"
        }
    }

    private func currentStepDescription(for stage: LiveEngineStage) -> String {
        switch stage {
        case .prefilter:
            "Checking alert details on this iPhone…"
        case .localContext:
            "Reading counterparty, amount, and account on this iPhone…"
        case .groundedSelection:
            "Verifying details against the original alert…"
        case .encryptedPersistence:
            "Saving transaction to your local ledger…"
        }
    }

    private func stageStatus(
        stage: LiveEngineStage,
        activeStage: LiveEngineStage
    ) -> (label: String, color: Color) {
        if stage.rawValue < activeStage.rawValue {
            return ("DONE", DirectionBColor.green)
        }
        if stage == activeStage {
            return ("LIVE", DirectionBColor.vermilion)
        }
        return ("WAIT", DirectionBColor.inkMuted)
    }
}
