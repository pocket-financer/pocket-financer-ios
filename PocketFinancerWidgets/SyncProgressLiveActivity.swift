import ActivityKit
import SwiftUI
import WidgetKit

struct SyncProgressLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SyncProgressActivityAttributes.self) { context in
            SyncProgressLockScreenView(state: context.state)
                .activityBackgroundTint(DirectionBColor.surface)
                .activitySystemActionForegroundColor(DirectionBColor.inkPrimary)
        } dynamicIsland: { context in
            let palette = SyncLiveActivityPalette(phase: context.state.phase)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        RamsCounterbalanceMark(
                            size: 20,
                            showsBackground: true,
                            backgroundColor: palette.islandMarkSurface,
                            inkColor: palette.islandPrimary,
                            accentColor: palette.islandAccent
                        )

                        SyncPhaseBadgeView(
                            phase: context.state.phase,
                            foreground: palette.islandAccent,
                            background: palette.islandAccentSoft
                        )
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.progressCounterText)
                        .font(DirectionBFont.monoAmount)
                        .foregroundStyle(palette.islandPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.state.statusTitle)
                            .font(DirectionBFont.sectionTitle)
                            .foregroundStyle(palette.islandPrimary)
                            .lineLimit(1)

                        ProgressView(value: context.state.progressFraction, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(palette.islandAccent)

                        HStack(alignment: .center, spacing: 8) {
                            Text(context.state.statusSubtitle)
                                .font(DirectionBFont.caption)
                                .foregroundStyle(
                                    context.state.phase == .paused
                                        ? palette.islandAccent
                                        : palette.islandMuted
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)

                            Spacer(minLength: 8)

                            SyncAggregateFooterReadout(
                                state: context.state,
                                foreground: palette.islandMuted
                            )
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                }
            } compactLeading: {
                SyncCompactLeadingView(phase: context.state.phase, palette: palette)
            } compactTrailing: {
                Text(context.state.compactTrailingText)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(
                        context.state.phase == .syncing
                            ? palette.islandPrimary
                            : palette.islandAccent
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 2)
            } minimal: {
                SyncMinimalView(state: context.state, palette: palette)
            }
            .keylineTint(palette.islandAccent)
        }
    }
}

private struct SyncProgressLockScreenView: View {
    let state: SyncProgressActivityAttributes.ContentState

    private var palette: SyncLiveActivityPalette {
        SyncLiveActivityPalette(phase: state.phase)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                RamsCounterbalanceMark(
                    size: 28,
                    showsBackground: true,
                    backgroundColor: DirectionBColor.surfaceRecessed,
                    inkColor: DirectionBColor.inkPrimary,
                    accentColor: palette.adaptiveAccent
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("POCKET FINANCER · ON-DEVICE")
                        .font(DirectionBFont.monoEyebrow)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .lineLimit(1)

                    Text(state.statusTitle)
                        .font(DirectionBFont.sectionTitle)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(state.progressCounterText)
                        .font(DirectionBFont.monoAmount)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .directionBSingleLineReadout()

                    SyncPhaseBadgeView(
                        phase: state.phase,
                        foreground: palette.adaptiveAccent,
                        background: palette.adaptiveAccentSoft
                    )
                }
            }

            ProgressView(value: state.progressFraction, total: 1.0)
                .progressViewStyle(.linear)
                .tint(palette.adaptiveAccent)

            HStack(alignment: .center, spacing: 8) {
                Text(state.statusSubtitle)
                    .font(state.phase == .paused ? DirectionBFont.bodyMedium : DirectionBFont.caption)
                    .foregroundStyle(
                        state.phase == .paused
                            ? palette.adaptiveAccent
                            : DirectionBColor.inkMuted
                    )
                    .lineLimit(1)

                Spacer(minLength: 8)

                SyncAggregateFooterReadout(
                    state: state,
                    foreground: DirectionBColor.inkMuted
                )
            }
        }
        .padding(16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(state.accessibilitySummary)
    }
}

private struct SyncCompactLeadingView: View {
    let phase: SyncProgressPhase
    let palette: SyncLiveActivityPalette

    var body: some View {
        switch phase {
        case .syncing:
            RamsCounterbalanceMark(
                size: 16,
                showsBackground: false,
                inkColor: palette.islandPrimary,
                accentColor: palette.islandAccent
            )
        case .paused:
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.islandAccent)
                .accessibilityHidden(true)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.islandAccent)
                .accessibilityHidden(true)
        }
    }
}

private struct SyncMinimalView: View {
    let state: SyncProgressActivityAttributes.ContentState
    let palette: SyncLiveActivityPalette

    var body: some View {
        switch state.phase {
        case .syncing:
            ZStack {
                Circle()
                    .stroke(palette.islandTrack, lineWidth: 2.5)

                Circle()
                    .trim(from: 0, to: max(0.08, state.progressFraction))
                    .stroke(
                        palette.islandAccent,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                Circle()
                    .fill(palette.islandAccent)
                    .frame(width: 4, height: 4)
            }
            .frame(width: 16, height: 16)
            .accessibilityLabel(state.progressCounterText)
        case .paused:
            Image(systemName: "pause.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(palette.islandAccent)
                .accessibilityLabel("Sync paused")
        case .completed:
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(palette.islandAccent)
                .accessibilityLabel("Sync complete")
        }
    }
}

private struct SyncPhaseBadgeView: View {
    let phase: SyncProgressPhase
    let foreground: Color
    let background: Color

    private var label: String {
        switch phase {
        case .syncing:
            "LIVE"
        case .paused:
            "PAUSED"
        case .completed:
            "DONE"
        }
    }

    var body: some View {
        Text(label)
            .font(DirectionBFont.monoBadge)
            .foregroundStyle(foreground)
            .directionBSingleLineReadout()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                background,
                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
            )
    }
}

private struct SyncAggregateFooterReadout: View {
    let state: SyncProgressActivityAttributes.ContentState
    let foreground: Color

    private var label: String {
        if state.phase == .completed {
            return "\(state.progressPercent)%"
        }

        var segments: [String] = []
        if state.importedCount > 0 {
            segments.append("\(state.importedCount) saved")
        }
        if state.needsReviewCount > 0 {
            segments.append("\(state.needsReviewCount) review")
        }
        if segments.isEmpty {
            return "\(state.progressPercent)%"
        }
        return segments.joined(separator: " · ")
    }

    var body: some View {
        Text(label)
            .font(DirectionBFont.monoEyebrow)
            .foregroundStyle(foreground)
            .directionBSingleLineReadout()
    }
}

private struct SyncLiveActivityPalette {
    let phase: SyncProgressPhase

    var adaptiveAccent: Color {
        switch phase {
        case .syncing:
            DirectionBColor.vermilion
        case .paused:
            DirectionBColor.amber
        case .completed:
            DirectionBColor.green
        }
    }

    var adaptiveAccentSoft: Color {
        switch phase {
        case .syncing:
            DirectionBColor.vermilionSoft
        case .paused:
            DirectionBColor.amberSoft
        case .completed:
            DirectionBColor.greenSoft
        }
    }

    var islandPrimary: Color { Color(uiColor: DirectionBColor.inkPrimarySpec.dark.uiColor) }
    var islandMuted: Color { Color(uiColor: DirectionBColor.inkMutedSpec.dark.uiColor) }
    var islandMarkSurface: Color { Color(uiColor: DirectionBColor.surfaceRecessedSpec.dark.uiColor) }
    var islandTrack: Color { Color(uiColor: DirectionBColor.ruleStrongSpec.dark.uiColor) }

    var islandAccent: Color {
        switch phase {
        case .syncing:
            Color(uiColor: DirectionBColor.vermilionSpec.dark.uiColor)
        case .paused:
            Color(uiColor: DirectionBColor.amberSpec.dark.uiColor)
        case .completed:
            Color(uiColor: DirectionBColor.greenSpec.dark.uiColor)
        }
    }

    var islandAccentSoft: Color {
        switch phase {
        case .syncing:
            Color(uiColor: DirectionBColor.vermilionSoftSpec.dark.uiColor)
        case .paused:
            Color(uiColor: DirectionBColor.amberSoftSpec.dark.uiColor)
        case .completed:
            Color(uiColor: DirectionBColor.greenSoftSpec.dark.uiColor)
        }
    }
}
