import Foundation
import SwiftData
import SwiftUI

struct MonthlyCashFlowEntry: Equatable, Sendable {
    let amountMinorUnits: Int64
    let currencyCode: String
    let direction: TransactionDirection
    let occurredAt: Date
}

struct MonthlyCurrencySummary: Equatable, Identifiable, Sendable {
    let currencyCode: String
    let creditsMinorUnits: Decimal
    let debitsMinorUnits: Decimal
    let transactionCount: Int

    nonisolated var id: String { currencyCode }
    nonisolated var netMinorUnits: Decimal { creditsMinorUnits - debitsMinorUnits }
}

struct MonthlyCashFlowSummary: Equatable, Sendable {
    let hero: MonthlyCurrencySummary
    let secondaryCurrencies: [MonthlyCurrencySummary]
    let allCurrencies: [MonthlyCurrencySummary]
    let primaryCurrencyCode: String

    nonisolated var isMultiCurrency: Bool { allCurrencies.count > 1 }
    nonisolated var showsFallbackCurrencyAsHero: Bool {
        hero.currencyCode != primaryCurrencyCode && hero.transactionCount > 0
    }

    static func build(
        transactions: [Transaction],
        primaryCurrencyCode: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> MonthlyCashFlowSummary {
        build(
            entries: transactions.map {
                MonthlyCashFlowEntry(
                    amountMinorUnits: $0.amountMinorUnits,
                    currencyCode: $0.currencyCode,
                    direction: $0.direction,
                    occurredAt: $0.occurredAt
                )
            },
            primaryCurrencyCode: primaryCurrencyCode,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    nonisolated static func build(
        entries: [MonthlyCashFlowEntry],
        primaryCurrencyCode: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> MonthlyCashFlowSummary {
        let normalizedPrimary =
            PrimaryCurrencySettings.normalizedSupportedCode(primaryCurrencyCode)
            ?? normalizedCurrencyCode(primaryCurrencyCode, fallback: PrimaryCurrencySettings.defaultCode)

        let monthInterval = calendar.dateInterval(of: .month, for: referenceDate)
        let monthEntries = entries.filter { entry in
            guard let monthInterval else { return true }
            return entry.occurredAt >= monthInterval.start && entry.occurredAt < monthInterval.end
        }

        var buckets: [String: (credits: Decimal, debits: Decimal, count: Int)] = [:]
        for entry in monthEntries {
            let code = normalizedCurrencyCode(entry.currencyCode, fallback: normalizedPrimary)
            var bucket = buckets[code] ?? (credits: .zero, debits: .zero, count: 0)
            switch entry.direction {
            case .credit:
                bucket.credits += Decimal(entry.amountMinorUnits)
            case .debit:
                bucket.debits += Decimal(entry.amountMinorUnits)
            }
            bucket.count += 1
            buckets[code] = bucket
        }

        if buckets.isEmpty {
            let emptyHero = MonthlyCurrencySummary(
                currencyCode: normalizedPrimary,
                creditsMinorUnits: .zero,
                debitsMinorUnits: .zero,
                transactionCount: 0
            )
            return MonthlyCashFlowSummary(
                hero: emptyHero,
                secondaryCurrencies: [],
                allCurrencies: [emptyHero],
                primaryCurrencyCode: normalizedPrimary
            )
        }

        let allSummaries = buckets.map { code, bucket in
            MonthlyCurrencySummary(
                currencyCode: code,
                creditsMinorUnits: bucket.credits,
                debitsMinorUnits: bucket.debits,
                transactionCount: bucket.count
            )
        }
        let sortedByActivity = allSummaries.sorted { lhs, rhs in
            if lhs.transactionCount != rhs.transactionCount {
                return lhs.transactionCount > rhs.transactionCount
            }
            return lhs.currencyCode < rhs.currencyCode
        }

        let hero: MonthlyCurrencySummary
        let secondaryCurrencies: [MonthlyCurrencySummary]
        if let primarySummary = allSummaries.first(where: { $0.currencyCode == normalizedPrimary }) {
            hero = primarySummary
            secondaryCurrencies = sortedByActivity.filter { $0.currencyCode != normalizedPrimary }
        } else {
            hero = sortedByActivity[0]
            secondaryCurrencies = Array(sortedByActivity.dropFirst())
        }

        return MonthlyCashFlowSummary(
            hero: hero,
            secondaryCurrencies: secondaryCurrencies,
            allCurrencies: [hero] + secondaryCurrencies,
            primaryCurrencyCode: normalizedPrimary
        )
    }

    private nonisolated static func normalizedCurrencyCode(_ rawCode: String, fallback: String) -> String {
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trimmed.isEmpty ? fallback : trimmed
    }
}

struct HomeView: View {
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @PrimaryCurrencyState private var primaryCurrency
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query private var alerts: [InboxAlert]

    @State private var selectedPrimaryCurrency = PrimaryCurrencySettings.currentCode
    @State private var heatmapMode: HeatmapMode = .out
    @State private var selectedDay: HeatmapDayKey?
    @State private var selectedCurrencyCode: String?
    @State private var selectedStatementMonth: HeatmapMonthKey?
    @State private var selectedReceiptTransaction: Transaction?
    @State private var showingManualImport = false

    private let onOpenTimeline: ((HeatmapDayKey?) -> Void)?
    private let onOpenReviewQueue: (() -> Void)?

    init(
        onOpenTimeline: ((HeatmapDayKey?) -> Void)? = nil,
        onOpenReviewQueue: (() -> Void)? = nil
    ) {
        self.onOpenTimeline = onOpenTimeline
        self.onOpenReviewQueue = onOpenReviewQueue
    }

    private var verifiedTransactions: [Transaction] {
        transactions.filter { $0.reviewState == .confirmed }
    }

    private var heatmapModel: CashFlowHeatmapModel {
        let accountLabelsByID = Dictionary(
            uniqueKeysWithValues: accounts.map { ($0.id, TransactionAccountFilter.displayLabel(for: $0)) }
        )
        let items = verifiedTransactions.map { transaction in
            let resolvedLabel = transaction.accountID.flatMap { accountLabelsByID[$0] } ?? transaction.accountLabel
            return HeatmapTransactionItem(
                id: transaction.id,
                amountMinorUnits: transaction.amountMinorUnits,
                currencyCode: transaction.currencyCode,
                direction: transaction.direction,
                merchant: transaction.merchant,
                accountLabel: resolvedLabel,
                occurredAt: transaction.occurredAt
            )
        }
        return CashFlowHeatmapModel.build(
            items: items,
            knownAccountLabels: Array(accountLabelsByID.values),
            primaryCurrencyCode: primaryCurrency.currentCode,
            selectedCurrencyCode: selectedCurrencyCode
        )
    }

    private var waitingAlertCount: Int {
        alerts.count { $0.status == .pending || $0.status == .processing }
    }

    private var openReviewCount: Int {
        let reviewTransactionIDs = Set(
            transactions
                .filter { $0.reviewState == .needsReview }
                .map(\.id)
        )
        return LiveEngineDeduplicator.reviewBadgeCount(
            reviewTransactionIDs: reviewTransactionIDs,
            alerts: alerts.map { (status: $0.status, transactionID: $0.transactionID) }
        )
    }

    private var transactionLookup: [UUID: Transaction] {
        Dictionary(uniqueKeysWithValues: verifiedTransactions.map { ($0.id, $0) })
    }

    var body: some View {
        let model = heatmapModel
        let activityItems = model.activityItems(for: selectedDay)
        let isJumpDisabled = selectedDay != nil && activityItems.isEmpty
        let lookup = transactionLookup

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    homeHeaderBar

                    if let active = liveEngine?.activeAlert {
                        HomeLiveEngineStrip(snapshot: active) {
                            liveEngine?.presentInspector()
                        }
                    }

                    if !primaryCurrency.isConfirmed {
                        PrimaryCurrencyConfirmationBanner(
                            selectedCurrency: $selectedPrimaryCurrency,
                            waitingAlertCount: waitingAlertCount
                        ) {
                            withAnimation {
                                PrimaryCurrencySettings.confirm(selectedPrimaryCurrency)
                            }
                        }
                    }

                    CashFlowHeatmapCard(
                        model: model,
                        mode: $heatmapMode,
                        selectedDay: $selectedDay,
                        selectedCurrencyCode: $selectedCurrencyCode,
                        onSelectMonth: { monthKey in
                            selectedStatementMonth = monthKey
                        }
                    )

                    if openReviewCount > 0 {
                        HomeNeedsReviewStrip(reviewCount: openReviewCount) {
                            onOpenReviewQueue?()
                        }
                    }

                    activitySection(
                        model: model,
                        activityItems: activityItems,
                        isJumpDisabled: isJumpDisabled,
                        lookup: lookup
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .directionBCanvas()
            .toolbarVisibility(.hidden, for: .navigationBar)
            .onAppear {
                selectedPrimaryCurrency = primaryCurrency.currentCode
            }
            .onChange(of: primaryCurrency.currentCode) { _, newValue in
                selectedPrimaryCurrency = newValue
            }
            .sheet(isPresented: $showingManualImport) {
                ManualAlertImportView()
            }
            .sheet(item: $selectedStatementMonth) { monthKey in
                MonthlyStatementSheet(statement: model.monthlyStatement(for: monthKey))
            }
            .sheet(item: $selectedReceiptTransaction) { transaction in
                VerifiedLedgerReceiptSheet(transaction: transaction)
            }
        }
    }

    private var homeHeaderBar: some View {
        HStack(spacing: 10) {
            RamsCounterbalanceMark(size: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text("Pocket Financer")
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)

                Text("ON-DEVICE · \(primaryCurrency.currentCode)")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                showingManualImport = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Alert")
                        .font(DirectionBFont.caption.weight(.medium))
                }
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
            .accessibilityLabel("Import Alert")
            .accessibilityIdentifier("home-import-alert-button")
        }
    }

    private func activitySection(
        model: CashFlowHeatmapModel,
        activityItems: [HeatmapTransactionItem],
        isJumpDisabled: Bool,
        lookup: [UUID: Transaction]
    ) -> some View {
        let headingText: String
        if let selectedDay {
            let dayTitle = CashFlowFormatters.dayHeading(
                for: selectedDay,
                todayKey: model.todayKey,
                yesterdayKey: model.yesterdayKey
            )
            headingText = "ENTRIES · \(dayTitle)"
        } else {
            headingText = "RECENT ACTIVITY"
        }

        let jumpTitle: String
        if let selectedDay, !isJumpDisabled {
            jumpTitle = "Timeline (\(CashFlowFormatters.shortDayLabel(for: selectedDay)))"
        } else {
            jumpTitle = "Timeline"
        }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(headingText)
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Button {
                    onOpenTimeline?(isJumpDisabled ? nil : selectedDay)
                } label: {
                    HStack(spacing: 3) {
                        Text(jumpTitle)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(DirectionBFont.monoSmall)
                    .foregroundStyle(isJumpDisabled ? DirectionBColor.inkMuted : DirectionBColor.vermilion)
                    .opacity(isJumpDisabled ? 0.35 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(isJumpDisabled)
                .directionBSingleLineReadout()
                .accessibilityIdentifier("home-timeline-jump-button")
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                if activityItems.isEmpty {
                    Text(
                        selectedDay != nil
                            ? "No verified entries on this day"
                            : "No verified entries yet"
                    )
                    .font(DirectionBFont.monoSmall)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .accessibilityIdentifier("home-activity-empty")
                } else {
                    ForEach(Array(activityItems.enumerated()), id: \.element.id) { index, item in
                        if let transaction = lookup[item.id] {
                            Button {
                                selectedReceiptTransaction = transaction
                            } label: {
                                HomeActivityRow(item: item, todayKey: model.todayKey)
                            }
                            .buttonStyle(.plain)
                        } else {
                            HomeActivityRow(item: item, todayKey: model.todayKey)
                        }

                        if index < activityItems.count - 1 {
                            DirectionBHairlineRule()
                        }
                    }
                }
            }
            .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
    }
}

private struct HomeLiveEngineStrip: View {
    let snapshot: LiveEngineActiveAlert
    let onInspect: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            PulsingVermilionDot(size: 8)

            VStack(alignment: .leading, spacing: 1) {
                Text("Local engine active")
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)

                Text(snapshot.stageSummary)
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onInspect) {
                Text("Inspect →")
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(DirectionBColor.vermilion)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        DirectionBColor.vermilionSoft,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .directionBSingleLineReadout()
            .accessibilityIdentifier("home-live-inspect-button")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-live-engine-strip")
    }
}

private struct HomeNeedsReviewStrip: View {
    let reviewCount: Int
    let onReview: () -> Void

    var body: some View {
        Button(action: onReview) {
            HStack(spacing: 10) {
                Circle()
                    .fill(DirectionBColor.vermilion)
                    .frame(width: 9, height: 9)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(reviewCount) alert\(reviewCount == 1 ? "" : "s") need review")
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text("Tap words in source alert to ground fields")
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 3) {
                    Text("Review")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .font(DirectionBFont.monoSmall)
                .foregroundStyle(DirectionBColor.vermilion)
                .directionBSingleLineReadout()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
        .accessibilityIdentifier("home-needs-review-strip")
    }
}

private struct HomeActivityRow: View {
    let item: HeatmapTransactionItem
    let todayKey: HeatmapDayKey

    private var subtitleText: String {
        let account = item.accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAccount = (account?.isEmpty == false ? account : nil) ?? "Unassigned"
        let timeString = CashFlowFormatters.activityTimestamp(for: item, todayKey: todayKey)
        return "\(resolvedAccount) · \(timeString)"
    }

    private var amountText: String {
        let signedValue = item.direction == .credit ? Decimal(item.amountMinorUnits) : -Decimal(item.amountMinorUnits)
        return CashFlowFormatters.signedAmount(
            minorUnits: signedValue,
            currencyCode: item.currencyCode,
            signed: true
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.merchant)
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)

                Text(subtitleText)
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(amountText)
                .font(DirectionBFont.monoSmall)
                .foregroundStyle(item.direction == .credit ? DirectionBColor.green : DirectionBColor.inkPrimary)
                .directionBSingleLineReadout()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

private struct PrimaryCurrencyConfirmationBanner: View {
    @Binding var selectedCurrency: String
    let waitingAlertCount: Int
    let onConfirm: () -> Void

    private var explanation: String {
        if waitingAlertCount > 0 {
            let plural = waitingAlertCount == 1 ? "" : "s"
            return "Alert processing is paused (\(waitingAlertCount) saved alert\(plural) waiting). "
                + "Confirm your fallback currency to resume local processing right away."
        }
        return "Alert processing is paused until you confirm your fallback currency. "
            + "Explicit currency markers in messages always take priority."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: CurrencyFormatter.symbolName(for: selectedCurrency, filled: true))
                    .font(.title3)
                    .foregroundStyle(DirectionBColor.amber)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Confirm your primary currency")
                        .font(DirectionBFont.cardTitle)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text(explanation)
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            LabeledContent("Primary currency") {
                Picker("Primary currency", selection: $selectedCurrency) {
                    ForEach(PrimaryCurrencySettings.supportedCodes, id: \.self) { code in
                        Text(code).tag(code)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("home-primary-currency-picker")
            }
            .font(DirectionBFont.bodyMedium)

            Button(action: onConfirm) {
                Label("Confirm \(selectedCurrency)", systemImage: "checkmark.circle.fill")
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
            .accessibilityIdentifier("home-confirm-primary-currency")
        }
        .directionBCard(
            padding: 16,
            cornerRadius: DirectionBRadius.card,
            background: DirectionBColor.surface,
            borderColor: DirectionBColor.amber
        )
        .accessibilityIdentifier("primary-currency-confirmation-banner")
    }
}
