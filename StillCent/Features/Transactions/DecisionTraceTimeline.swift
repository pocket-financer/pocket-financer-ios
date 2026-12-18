import SwiftUI

struct DecisionTraceTimeline: View {
    let events: [SmsProcessingTraceEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if events.isEmpty {
                Text("No decision trace recorded for this alert.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    let isLast = index == events.count - 1
                    traceRow(for: event, isLast: isLast)
                }
            }
        }
    }

    private func traceRow(for event: SmsProcessingTraceEvent, isLast: Bool) -> some View {
        let statusTint = color(event.statusRawValue)
        let statusSoft = softColor(event.statusRawValue)

        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                Image(systemName: icon(event.statusRawValue))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(statusTint)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)

                if !isLast {
                    Rectangle()
                        .fill(DirectionBColor.rule)
                        .frame(width: DirectionBRadius.hairline)
                        .frame(maxHeight: .infinity)
                        .padding(.vertical, 3)
                        .accessibilityHidden(true)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(formattedStageName(event.stageRawValue))
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)

                    Spacer(minLength: 8)

                    Text(event.statusRawValue.uppercased())
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(statusTint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            statusSoft,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                        .directionBSingleLineReadout()
                }

                if !event.reasonCodes.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(event.reasonCodes, id: \.self) { code in
                            Text(code)
                                .font(DirectionBFont.monoSmall)
                                .foregroundStyle(DirectionBColor.inkMuted)
                                .textSelection(.enabled)
                        }
                    }
                }

                if let detail = event.detailJSON, !detail.isEmpty {
                    DisclosureGroup {
                        Text(detail)
                            .font(DirectionBFont.monoToken)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                            .padding(.top, 4)
                    } label: {
                        Text("Stored detail")
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .tint(DirectionBColor.inkMuted)
                }
            }
            .padding(.bottom, isLast ? 0 : 12)
        }
        .accessibilityElement(children: .contain)
    }

    private func formattedStageName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private func icon(_ status: String) -> String {
        switch status {
        case "completed": "checkmark.circle.fill"
        case "failed": "xmark.octagon.fill"
        case "retained": "tray.full.fill"
        case "interrupted": "pause.circle.fill"
        case "running": "hourglass.circle.fill"
        default: "circle"
        }
    }

    private func color(_ status: String) -> Color {
        switch status {
        case "completed": DirectionBColor.green
        case "failed": DirectionBColor.vermilion
        case "retained", "interrupted", "running": DirectionBColor.amber
        default: DirectionBColor.inkMuted
        }
    }

    private func softColor(_ status: String) -> Color {
        switch status {
        case "completed": DirectionBColor.greenSoft
        case "failed": DirectionBColor.vermilionSoft
        case "retained", "interrupted", "running": DirectionBColor.amberSoft
        default: DirectionBColor.surfaceRecessed
        }
    }
}
