import Foundation
import SwiftUI

struct MonthlyStatementSheet: View {
    let statement: MonthlyStatementSummary
    @Environment(\.dismiss) private var dismiss

    private var maxMerchantAmount: Decimal {
        statement.topOutflowMerchants.first?.amountMinorUnits ?? 1
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            DirectionBHairlineRule()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    threeUpSummaryCards
                    topMerchantsSection
                    accountSplitSection
                }
                .padding(16)
            }
        }
        .directionBCanvas()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("monthly-statement-sheet")
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("MONTHLY STATEMENT · \(statement.currencyCode)")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                Text(statement.fullLabel)
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
            }

            Spacer(minLength: 8)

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
            .accessibilityLabel("Close Monthly Statement")
            .accessibilityIdentifier("monthly-statement-close-button")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var threeUpSummaryCards: some View {
        HStack(spacing: 8) {
            summaryMetricCard(
                title: "OUTFLOW",
                value: CashFlowFormatters.compactAmount(
                    minorUnits: statement.outflowMinorUnits,
                    currencyCode: statement.currencyCode
                ),
                color: DirectionBColor.vermilion
            )
            summaryMetricCard(
                title: "INFLOW",
                value: CashFlowFormatters.compactAmount(
                    minorUnits: statement.inflowMinorUnits,
                    currencyCode: statement.currencyCode
                ),
                color: DirectionBColor.green
            )
            summaryMetricCard(
                title: "NET",
                value: CashFlowFormatters.compactAmount(
                    minorUnits: statement.netMinorUnits,
                    currencyCode: statement.currencyCode,
                    signed: true
                ),
                color: statement.netMinorUnits > .zero ? DirectionBColor.green : DirectionBColor.inkPrimary
            )
        }
    }

    private func summaryMetricCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
            Text(value)
                .font(DirectionBFont.monoAmount)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .directionBCard(padding: 10, cornerRadius: DirectionBRadius.row)
    }

    private var topMerchantsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TOP OUTFLOW MERCHANTS")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)

            if statement.topOutflowMerchants.isEmpty {
                Text("No verified outflows recorded in \(statement.fullLabel).")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(statement.topOutflowMerchants) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(item.merchant)
                                    .font(DirectionBFont.bodyMedium)
                                    .foregroundStyle(DirectionBColor.inkPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(
                                    CashFlowFormatters.signedAmount(
                                        minorUnits: item.amountMinorUnits,
                                        currencyCode: statement.currencyCode,
                                        signed: false
                                    )
                                )
                                .font(DirectionBFont.monoSmall)
                                .foregroundStyle(DirectionBColor.inkPrimary)
                                .directionBSingleLineReadout()
                            }

                            GeometryReader { proxy in
                                let fraction = merchantFraction(item.amountMinorUnits)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(DirectionBColor.surfaceRecessed)
                                    Capsule()
                                        .fill(DirectionBColor.vermilion)
                                        .frame(width: max(proxy.size.width * 0.08, proxy.size.width * fraction))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
                .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
            }
        }
    }

    private var accountSplitSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BY ACCOUNT")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)

            if statement.accountSplits.isEmpty {
                Text("No account activity recorded in \(statement.fullLabel).")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(statement.accountSplits.enumerated()), id: \.element.id) { index, split in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(split.label)
                                    .font(DirectionBFont.monoSmall)
                                    .foregroundStyle(DirectionBColor.inkPrimary)
                                    .lineLimit(1)
                                Text("\(split.transactionCount) \(split.transactionCount == 1 ? "entry" : "entries")")
                                    .font(DirectionBFont.monoEyebrow)
                                    .foregroundStyle(DirectionBColor.inkMuted)
                            }

                            Spacer(minLength: 8)

                            VStack(alignment: .trailing, spacing: 2) {
                                Text(
                                    CashFlowFormatters.signedAmount(
                                        minorUnits: -split.outflowMinorUnits,
                                        currencyCode: statement.currencyCode,
                                        signed: split.outflowMinorUnits > .zero
                                    )
                                )
                                .font(DirectionBFont.monoSmall)
                                .foregroundStyle(DirectionBColor.inkPrimary)

                                if split.inflowMinorUnits > .zero {
                                    Text(
                                        CashFlowFormatters.signedAmount(
                                            minorUnits: split.inflowMinorUnits,
                                            currencyCode: statement.currencyCode,
                                            signed: true
                                        )
                                    )
                                    .font(DirectionBFont.monoEyebrow)
                                    .foregroundStyle(DirectionBColor.green)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)

                        if index < statement.accountSplits.count - 1 {
                            DirectionBHairlineRule()
                        }
                    }
                }
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
            }
        }
    }

    private func merchantFraction(_ amount: Decimal) -> CGFloat {
        let maxDouble = NSDecimalNumber(decimal: maxMerchantAmount).doubleValue
        guard maxDouble > 0 else { return 0 }
        let valueDouble = NSDecimalNumber(decimal: amount).doubleValue
        return CGFloat(min(1.0, max(0.0, valueDouble / maxDouble)))
    }
}
