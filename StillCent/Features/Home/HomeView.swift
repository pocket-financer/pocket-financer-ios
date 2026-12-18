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
    @Environment(\.modelContext) private var modelContext
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @Environment(AlertSyncCoordinator.self) private var syncCoordinator: AlertSyncCoordinator?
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
    private let onOpenCounterpartyFilter: ((String) -> Void)?
    private let onOpenAccountFilter: ((String) -> Void)?

    init(
        onOpenTimeline: ((HeatmapDayKey?) -> Void)? = nil,
        onOpenReviewQueue: (() -> Void)? = nil,
        onOpenCounterpartyFilter: ((String) -> Void)? = nil,
        onOpenAccountFilter: ((String) -> Void)? = nil
    ) {
        self.onOpenTimeline = onOpenTimeline
        self.onOpenReviewQueue = onOpenReviewQueue
        self.onOpenCounterpartyFilter = onOpenCounterpartyFilter
        self.onOpenAccountFilter = onOpenAccountFilter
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
        alerts.count { ($0.status == .pending || $0.status == .processing) && !$0.rawBody.isEmpty }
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

    private var hasReceivedShortcutAlert: Bool {
        alerts.contains { $0.originRawValue == AlertOrigin.shortcut.rawValue }
    }

    private var showsToolbarSyncButton: Bool {
        waitingAlertCount > 0 || (liveEngine?.isActive ?? false)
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
                    if !primaryCurrency.isConfirmed {
                        PrimaryCurrencyConfirmationBanner(
                            selectedCurrency: $selectedPrimaryCurrency,
                            waitingAlertCount: waitingAlertCount
                        ) {
                            withAnimation {
                                PrimaryCurrencySettings.confirm(selectedPrimaryCurrency)
                            }
                            Task {
                                let pendingCount = AlertIngestionService.pendingAlertCount(in: modelContext)
                                await DailySyncNotificationManager.refreshDailySchedule(
                                    pendingCount: pendingCount
                                )
                            }
                        }
                    } else if let active = liveEngine?.activeAlert {
                        HomeLiveEngineStrip(snapshot: active) {
                            liveEngine?.presentInspector()
                        }
                    } else if waitingAlertCount > 0 {
                        HomePendingSyncStrip(waitingCount: waitingAlertCount) {
                            syncCoordinator?.startForegroundSync(
                                context: modelContext,
                                liveEngine: liveEngine
                            )
                        }
                    } else if let syncNotice = syncCoordinator?.lastSyncNotice {
                        HomeSyncNoticeStrip(message: syncNotice) {
                            syncCoordinator?.dismissNotice()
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
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(alignment: .center, spacing: 8) {
                        RamsCounterbalanceMark(size: 24)

                        VStack(alignment: .leading, spacing: 1) {
                            Text("StillCent")
                                .font(.system(size: 13.5, weight: .semibold, design: .default))
                                .foregroundStyle(DirectionBColor.inkPrimary)
                                .lineLimit(1)

                            Text("ON-DEVICE · \(primaryCurrency.currentCode)")
                                .font(.system(size: 9, weight: .medium, design: .monospaced).monospacedDigit())
                                .tracking(0.3)
                                .foregroundStyle(DirectionBColor.inkMuted)
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: true)
                    }
                    .padding(.leading, 2)
                    .padding(.trailing, 8)
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if showsToolbarSyncButton {
                        Button {
                            handleSyncTap()
                        } label: {
                            Label("Sync", systemImage: "arrow.clockwise")
                                .labelStyle(.titleAndIcon)
                                .font(DirectionBFont.caption.weight(.medium))
                                .foregroundStyle(
                                    (liveEngine?.isActive ?? false)
                                        ? DirectionBColor.vermilion
                                        : DirectionBColor.inkPrimary
                                )
                        }
                        .accessibilityLabel(
                            (liveEngine?.isActive ?? false)
                                ? "View Active Sync"
                                : "Sync Waiting Alerts"
                        )
                        .accessibilityIdentifier("home-sync-button")
                    }

                    Button {
                        showingManualImport = true
                    } label: {
                        Label("Add", systemImage: "plus")
                            .labelStyle(.titleAndIcon)
                            .font(DirectionBFont.caption.weight(.medium))
                            .foregroundStyle(DirectionBColor.inkPrimary)
                    }
                    .accessibilityLabel("Add Transaction")
                    .accessibilityIdentifier("home-import-alert-button")
                }
            }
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
                MonthlyStatementSheet(
                    statement: model.monthlyStatement(for: monthKey),
                    availableCurrencies: model.availableCurrencies,
                    onSelectCurrency: { code in
                        selectedCurrencyCode = code
                    },
                    onSelectCounterparty: onOpenCounterpartyFilter,
                    onSelectAccount: onOpenAccountFilter
                )
            }
            .sheet(item: $selectedReceiptTransaction) { transaction in
                VerifiedLedgerReceiptSheet(transaction: transaction)
            }
        }
    }

    private func handleSyncTap() {
        if liveEngine?.isActive == true {
            liveEngine?.presentInspector()
        } else {
            syncCoordinator?.startForegroundSync(context: modelContext, liveEngine: liveEngine)
        }
    }

    private func activitySection(
        model: CashFlowHeatmapModel,
        activityItems: [HeatmapTransactionItem],
        isJumpDisabled: Bool,
        lookup: [UUID: Transaction]
    ) -> some View {
        let showGetStarted = verifiedTransactions.isEmpty && selectedDay == nil
        let headingText: String
        if let selectedDay {
            headingText = CashFlowFormatters.dayHeading(
                for: selectedDay,
                todayKey: model.todayKey,
                yesterdayKey: model.yesterdayKey
            )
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

            if showGetStarted {
                HomeGetStartedCard(
                    showsAutomationOption: !hasReceivedShortcutAlert,
                    onAddFirstEntry: {
                        showingManualImport = true
                    }
                )
            } else {
                VStack(spacing: 0) {
                    if activityItems.isEmpty {
                        Text(
                            selectedDay != nil
                                ? "No transactions on this day"
                                : "No transactions yet"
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
}

private struct HomeGetStartedCard: View {
    let showsAutomationOption: Bool
    let onAddFirstEntry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("GET STARTED")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                Text("Ready for your first transaction")
                    .font(DirectionBFont.cardTitle)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Text("Connect Shortcuts for automatic logging, or add an entry manually.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if showsAutomationOption {
                DirectionBHairlineRule()

                NavigationLink {
                    AutomationSetupView()
                } label: {
                    actionRow(
                        symbol: "command",
                        symbolTint: DirectionBColor.vermilion,
                        symbolBackground: DirectionBColor.vermilionSoft,
                        title: "Connect Automatic Capture",
                        subtitle: "Apple Pay, notifications & Bank SMS"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-get-started-automation-button")
            }

            DirectionBHairlineRule()

            Button(action: onAddFirstEntry) {
                actionRow(
                    symbol: "plus",
                    symbolTint: DirectionBColor.inkPrimary,
                    symbolBackground: DirectionBColor.surfaceRecessed,
                    title: "Add Your First Entry",
                    subtitle: "Log cash or any spend in seconds"
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home-get-started-add-button")
        }
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-get-started-card")
    }

    private func actionRow(
        symbol: String,
        symbolTint: Color,
        symbolBackground: Color,
        title: String,
        subtitle: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(symbolTint)
                .frame(width: 28, height: 28)
                .background(
                    symbolBackground,
                    in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Text(subtitle)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DirectionBColor.inkMuted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

private struct HomeLiveEngineStrip: View {
    let snapshot: LiveEngineActiveAlert
    let onInspect: () -> Void

    private var consumerStageSummary: String {
        let stepLabel: String
        switch snapshot.stage {
        case .prefilter:
            stepLabel = "Checking details"
        case .localContext:
            stepLabel = "Reading alert"
        case .groundedSelection:
            stepLabel = "Verifying details"
        case .encryptedPersistence:
            stepLabel = "Saving"
        }
        return "\(snapshot.alertIndex) of \(snapshot.alertTotal) · \(stepLabel)"
    }

    var body: some View {
        HStack(spacing: 10) {
            PulsingVermilionDot(size: 8)

            VStack(alignment: .leading, spacing: 1) {
                Text("Reading alerts on this iPhone")
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)

                Text(consumerStageSummary)
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onInspect) {
                HStack(spacing: 3) {
                    Text("View")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                }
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
        .padding(.vertical, 8)
        .frame(minHeight: 40)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-live-engine-strip")
    }
}

private struct HomePendingSyncStrip: View {
    let waitingCount: Int
    let onSyncNow: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(DirectionBColor.amber)
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(waitingCount) new alert\(waitingCount == 1 ? "" : "s") ready")
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)
                Text("Tap to update your ledger")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onSyncNow) {
                Text("Sync Now")
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(DirectionBColor.canvas)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        DirectionBColor.vermilion,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .directionBSingleLineReadout()
            .accessibilityIdentifier("home-pending-sync-now-button")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-pending-sync-strip")
    }
}

private struct HomeSyncNoticeStrip: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(DirectionBColor.green)
                .accessibilityHidden(true)

            Text(message)
                .font(DirectionBFont.caption)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss sync notice")
            .accessibilityIdentifier("home-sync-notice-dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-sync-notice")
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
                    Text("\(reviewCount) transaction\(reviewCount == 1 ? "" : "s") to confirm")
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text("Quick check before they're finalized")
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
                .font(DirectionBFont.tabularMono(.footnote, weight: .semibold))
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
            return "Alert syncing is paused (\(waitingAlertCount) saved alert\(plural) waiting). "
                + "Confirm your primary currency so waiting alerts can sync locally."
        }
        return "Alert syncing is paused until you confirm your primary currency. "
            + "Currencies named in alerts always take priority."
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
