import Foundation
import SwiftUI

struct MonthlyStatementSheet: View {
    let statement: MonthlyStatementSummary
    let availableCurrencies: [String]
    let onSelectCurrency: ((String) -> Void)?
    let onSelectCounterparty: ((String) -> Void)?
    let onSelectAccount: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss

    init(
        statement: MonthlyStatementSummary,
        availableCurrencies: [String] = [],
        onSelectCurrency: ((String) -> Void)? = nil,
        onSelectCounterparty: ((String) -> Void)? = nil,
        onSelectAccount: ((String) -> Void)? = nil
    ) {
        self.statement = statement
        self.availableCurrencies = availableCurrencies
        self.onSelectCurrency = onSelectCurrency
        self.onSelectCounterparty = onSelectCounterparty
        self.onSelectAccount = onSelectAccount
    }

    private var maxMerchantAmount: Decimal {
        statement.topOutflowMerchants.first?.amountMinorUnits ?? 1
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statementPeriodHeader
                    threeUpSummaryCards
                    topMerchantsSection
                    accountSplitSection
                }
                .padding(16)
            }
            .directionBCanvas()
            .navigationTitle("Monthly Statement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                    .accessibilityLabel("Close Monthly Statement")
                    .accessibilityIdentifier("monthly-statement-close-button")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sensitiveSceneCover()
        .accessibilityIdentifier("monthly-statement-sheet")
    }

    private var statementPeriodHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(statement.fullLabel)
                .font(DirectionBFont.cardTitle)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if availableCurrencies.count > 1, let onSelectCurrency {
                Menu {
                    ForEach(availableCurrencies, id: \.self) { code in
                        Button {
                            onSelectCurrency(code)
                        } label: {
                            if code == statement.currencyCode {
                                Label(code, systemImage: "checkmark")
                            } else {
                                Text(code)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(statement.currencyCode)
                        Text("▾")
                    }
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .directionBRecessed(cornerRadius: DirectionBRadius.chip)
                }
                .directionBSingleLineReadout()
                .accessibilityIdentifier("monthly-statement-currency")
            } else {
                Text(statement.currencyCode)
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .directionBSingleLineReadout()
            }
        }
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
            Text("TOP OUTFLOW COUNTERPARTIES")
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)

            if statement.topOutflowMerchants.isEmpty {
                Text("No outflows recorded in \(statement.fullLabel).")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(statement.topOutflowMerchants) { item in
                        if let onSelectCounterparty {
                            Button {
                                dismiss()
                                onSelectCounterparty(item.merchant)
                            } label: {
                                counterpartyRowContent(item, showsDisclosure: true)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                        } else {
                            counterpartyRowContent(item, showsDisclosure: false)
                        }
                    }
                }
                .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
            }
        }
    }

    private func counterpartyRowContent(_ item: MerchantOutflowTotal, showsDisclosure: Bool) -> some View {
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

                if showsDisclosure {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .accessibilityHidden(true)
                }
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
                        if let onSelectAccount {
                            Button {
                                dismiss()
                                onSelectAccount(split.label)
                            } label: {
                                accountSplitRowContent(split, showsDisclosure: true)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                        } else {
                            accountSplitRowContent(split, showsDisclosure: false)
                        }

                        if index < statement.accountSplits.count - 1 {
                            DirectionBHairlineRule()
                        }
                    }
                }
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
            }
        }
    }

    private func accountSplitRowContent(_ split: AccountCashFlowSplit, showsDisclosure: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(split.label)
                    .font(DirectionBFont.monoSmall)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(split.transactionCount) \(split.transactionCount == 1 ? "transaction" : "transactions")")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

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
                .directionBSingleLineReadout()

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
                    .directionBSingleLineReadout()
                }
            }

            if showsDisclosure {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func merchantFraction(_ amount: Decimal) -> CGFloat {
        let maxDouble = NSDecimalNumber(decimal: maxMerchantAmount).doubleValue
        guard maxDouble > 0 else { return 0 }
        let valueDouble = NSDecimalNumber(decimal: amount).doubleValue
        return CGFloat(min(1.0, max(0.0, valueDouble / maxDouble)))
    }
}
