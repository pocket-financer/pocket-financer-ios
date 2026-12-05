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
        VStack(spacing: 0) {
            headerBar
            DirectionBHairlineRule()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let active = liveEngine.activeAlert {
                        sourceAlertCard(active)
                        pipelineCard(activeStage: active.stage)
                        honestPlatformCard
                        stopButton
                    } else {
                        idleCard
                    }
                }
                .padding(16)
            }
        }
        .directionBCanvas()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("live-engine-inspector-sheet")
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            if liveEngine.isActive {
                PulsingVermilionDot(size: 8)
            } else {
                Circle()
                    .fill(DirectionBColor.inkMuted)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Live Engine Inspector")
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Text("SINGLE CANONICAL SHEET · IOS")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }

            Spacer(minLength: 8)

            Button {
                liveEngine.dismissInspector()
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
            .accessibilityLabel("Close Live Engine Inspector")
            .accessibilityIdentifier("live-engine-close-button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func sourceAlertCard(_ active: LiveEngineActiveAlert) -> some View {
        let senderHeader = active.trimmedSender.isEmpty ? "SOURCE" : "SOURCE · \(active.trimmedSender)"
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
                        Text(stage.title)
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(stage.description)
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

    private var honestPlatformCard: some View {
        Text(
            "iOS runs Apple Foundation Models via structured generation — per-token telemetry is not exposed "
                + "by the OS, so iOS displays clean stage transitions and final grounded verification."
        )
        .font(DirectionBFont.caption)
        .foregroundStyle(DirectionBColor.inkMuted)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBRecessed(cornerRadius: DirectionBRadius.row)
    }

    private var stopButton: some View {
        Button {
            liveEngine.stopActiveProcessing()
        } label: {
            Text(liveEngine.isStopping ? "Stopping Active Processing…" : "Stop Active Processing")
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
            Text("Engine Idle")
                .font(DirectionBFont.cardTitle)
                .foregroundStyle(DirectionBColor.inkPrimary)
            Text("All saved alerts have finished local on-device processing.")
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
