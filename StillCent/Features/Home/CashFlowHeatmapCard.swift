import SwiftUI

struct CashFlowHeatmapCard: View {
    let model: CashFlowHeatmapModel
    @Binding var mode: HeatmapMode
    @Binding var selectedDay: HeatmapDayKey?
    @Binding var selectedCurrencyCode: String?
    let onSelectMonth: (HeatmapMonthKey) -> Void

    private static let weekdayRailLabels = ["M", "", "W", "", "F", "", "S"]

    private var readout: HeatmapHeroReadout {
        model.heroReadout(for: selectedDay, mode: mode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            DirectionBHairlineRule()
            heatmapGridSection
            legendFooter
        }
        .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
        .sensoryFeedback(.selection, trigger: selectedDay)
        .accessibilityIdentifier("monthly-summary")
    }

    private var headerSection: some View {
        let inflowText = CashFlowFormatters.compactAmount(
            minorUnits: readout.inflowMinorUnits,
            currencyCode: model.activeCurrencyCode
        )
        let outflowText = CashFlowFormatters.compactAmount(
            minorUnits: readout.outflowMinorUnits,
            currencyCode: model.activeCurrencyCode
        )

        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    headerContextStrip(fixedWidth: true)
                    Spacer(minLength: 4)
                    headerTrailingControls
                }

                VStack(alignment: .leading, spacing: 6) {
                    headerContextStrip(fixedWidth: false)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        headerTrailingControls
                    }
                }
            }

            Text(readout.primaryAmountText)
                .font(DirectionBFont.heroFigure)
                .foregroundStyle(readout.isPrimaryPositiveGreen ? DirectionBColor.green : DirectionBColor.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .padding(.top, 2)
                .accessibilityIdentifier("heatmap-hero-amount")

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    breakdownModeText
                    breakdownInflowText(inflowText)
                    breakdownOutflowText(outflowText)
                }

                VStack(alignment: .leading, spacing: 4) {
                    breakdownModeText
                    HStack(spacing: 12) {
                        breakdownInflowText(inflowText)
                        breakdownOutflowText(outflowText)
                    }
                }
            }
            .font(DirectionBFont.monoSmall)
        }
    }

    private func headerContextStrip(fixedWidth: Bool) -> some View {
        HStack(spacing: 6) {
            Text(readout.contextLabel)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .lineLimit(1)
                .fixedSize(horizontal: fixedWidth, vertical: false)

            if selectedDay != nil {
                Button("Reset") {
                    selectedDay = nil
                }
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.vermilion)
                .underline()
                .buttonStyle(.plain)
                .directionBSingleLineReadout()
                .accessibilityIdentifier("heatmap-reset-day-button")
            }
        }
    }

    private var headerTrailingControls: some View {
        HStack(spacing: 8) {
            if model.showsCurrencySelector {
                currencyMenuPill
            }

            modeSegmentedControl
        }
    }

    private var breakdownModeText: some View {
        Text(readout.modeLabel)
            .foregroundStyle(DirectionBColor.inkMuted)
            .directionBSingleLineReadout()
    }

    private func breakdownInflowText(_ text: String) -> some View {
        Text("↑ \(text)")
            .foregroundStyle(DirectionBColor.green)
            .directionBSingleLineReadout()
    }

    private func breakdownOutflowText(_ text: String) -> some View {
        Text("↓ \(text)")
            .foregroundStyle(DirectionBColor.vermilion)
            .directionBSingleLineReadout()
    }

    private var currencyMenuPill: some View {
        Menu {
            ForEach(model.availableCurrencies, id: \.self) { code in
                Button {
                    selectedCurrencyCode = code
                    selectedDay = nil
                } label: {
                    if code == model.activeCurrencyCode {
                        Label(code, systemImage: "checkmark")
                    } else {
                        Text(code)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(model.activeCurrencyCode)
                Text("▾")
            }
            .font(DirectionBFont.monoBadge)
            .foregroundStyle(DirectionBColor.inkPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .directionBRecessed(cornerRadius: DirectionBRadius.chip)
        }
        .directionBSingleLineReadout()
        .accessibilityIdentifier("monthly-summary-currency")
    }

    private var modeSegmentedControl: some View {
        HStack(spacing: 2) {
            ForEach(HeatmapMode.allCases) { option in
                let isSelected = mode == option
                Button {
                    mode = option
                } label: {
                    Text(option.title)
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                        .directionBSingleLineReadout()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(DirectionBColor.surface)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("heatmap-mode-\(option.rawValue)")
            }
        }
        .padding(2)
        .directionBRecessed(cornerRadius: DirectionBRadius.chip)
    }

    private var heatmapGridSection: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 6) {
                Text(" ")
                    .font(DirectionBFont.monoEyebrow)
                    .lineLimit(1)
                    .hidden()

                VStack(spacing: 3) {
                    ForEach(Array(Self.weekdayRailLabels.enumerated()), id: \.offset) { _, label in
                        Text(label)
                            .font(DirectionBFont.monoEyebrow)
                            .foregroundStyle(DirectionBColor.inkMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .frame(minWidth: 14, minHeight: 14, maxHeight: 14)
                    }
                }
            }
            .padding(.vertical, 3)
            .accessibilityHidden(true)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(model.monthBlocks.enumerated()), id: \.element.id) { index, block in
                        HStack(alignment: .top, spacing: 0) {
                            if index > 0 {
                                DirectionBHairlineRule(
                                    axis: .vertical,
                                    color: DirectionBColor.ruleStrong
                                )
                                .padding(.horizontal, 10)
                            }

                            monthColumnBlock(block)
                        }
                    }
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 3)
            }
            .defaultScrollAnchor(.trailing)
        }
    }

    private func monthColumnBlock(_ block: HeatmapMonthBlock) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                onSelectMonth(block.monthKey)
            } label: {
                HStack(spacing: 3) {
                    Text(block.shortLabel)
                    Text("↗")
                        .opacity(0.65)
                }
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .directionBSingleLineReadout()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(block.fullLabel) statement")
            .accessibilityIdentifier("heatmap-month-\(block.id)")

            HStack(alignment: .top, spacing: 3) {
                ForEach(block.weeks) { week in
                    VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { rowIndex in
                            if let dayKey = week.days[rowIndex] {
                                dayCell(dayKey)
                            } else {
                                Color.clear
                                    .frame(width: 14, height: 14)
                            }
                        }
                    }
                }
            }
        }
    }

    private func dayCell(_ dayKey: HeatmapDayKey) -> some View {
        let visual = model.cellVisual(for: dayKey, mode: mode)
        let isSelected = selectedDay == dayKey
        let isToday = model.todayKey == dayKey

        return Button {
            selectedDay = isSelected ? nil : dayKey
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: DirectionBRadius.heatmapCell, style: .continuous)
                    .fill(cellColor(for: visual))
                    .frame(width: 14, height: 14)

                if visual == .balanced {
                    Circle()
                        .strokeBorder(DirectionBColor.ruleStrong, lineWidth: 1)
                        .frame(width: 6, height: 6)
                }

                if isSelected {
                    RoundedRectangle(cornerRadius: DirectionBRadius.heatmapCell + 1, style: .continuous)
                        .strokeBorder(DirectionBColor.canvas, lineWidth: 1.5)
                        .frame(width: 16, height: 16)
                    RoundedRectangle(cornerRadius: DirectionBRadius.heatmapCell + 2, style: .continuous)
                        .strokeBorder(DirectionBColor.inkPrimary, lineWidth: 1.5)
                        .frame(width: 18, height: 18)
                } else if isToday {
                    RoundedRectangle(cornerRadius: DirectionBRadius.heatmapCell, style: .continuous)
                        .strokeBorder(DirectionBColor.inkPrimary, lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                }
            }
            .frame(width: 14, height: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dayAccessibilityLabel(for: dayKey))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("heatmap-day-\(dayKey.isoString)")
    }

    private var legendFooter: some View {
        HStack(spacing: 8) {
            Text("Tap day · Tap month")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                if mode == .net {
                    Text("Out")
                    legendSquare(DirectionBColor.outflowLevel(4))
                    legendSquare(DirectionBColor.outflowLevel(2))
                    legendSquare(DirectionBColor.surfaceRecessed)
                    legendSquare(DirectionBColor.inflowLevel(2))
                    legendSquare(DirectionBColor.inflowLevel(4))
                    Text("In")
                } else {
                    Text("Less")
                    legendSquare(DirectionBColor.surfaceRecessed)
                    ForEach(1...4, id: \.self) { level in
                        legendSquare(
                            mode == .out
                                ? DirectionBColor.outflowLevel(level)
                                : DirectionBColor.inflowLevel(level)
                        )
                    }
                    Text("More")
                }
            }
            .font(DirectionBFont.monoEyebrow)
            .foregroundStyle(DirectionBColor.inkMuted)
        }
    }

    private func legendSquare(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(color)
            .frame(width: 10, height: 10)
    }

    private func cellColor(for visual: HeatmapCellVisual) -> Color {
        switch visual {
        case .empty, .balanced:
            DirectionBColor.surfaceRecessed
        case .outflow(let level):
            DirectionBColor.outflowLevel(level)
        case .inflow(let level):
            DirectionBColor.inflowLevel(level)
        }
    }

    private func dayAccessibilityLabel(for dayKey: HeatmapDayKey) -> String {
        guard let summary = model.dayMap[dayKey], summary.transactionCount > 0 else {
            return "\(dayKey.isoString), no verified entries"
        }
        let outText = CashFlowFormatters.compactAmount(
            minorUnits: summary.outflowMinorUnits,
            currencyCode: model.activeCurrencyCode
        )
        let inText = CashFlowFormatters.compactAmount(
            minorUnits: summary.inflowMinorUnits,
            currencyCode: model.activeCurrencyCode
        )
        return "\(dayKey.isoString), outflow \(outText), inflow \(inText)"
    }
}
