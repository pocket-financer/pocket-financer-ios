import Foundation
import SwiftData
import SwiftUI

private enum ReviewSheetTarget: Identifiable {
    case reviewCase(SmsReviewCase, InboxAlert)
    case transactionEdit(Transaction)
    case alertDetail(InboxAlert)

    var id: UUID {
        switch self {
        case .reviewCase(let reviewCase, _):
            reviewCase.id
        case .transactionEdit(let transaction):
            transaction.id
        case .alertDetail(let alert):
            alert.id
        }
    }
}

struct TransactionsView: View {
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @PrimaryCurrencyState private var primaryCurrency
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query(sort: \InboxAlert.createdAt, order: .reverse) private var alerts: [InboxAlert]
    @Query(sort: \SmsReviewCase.updatedAt, order: .reverse) private var reviewCases: [SmsReviewCase]
    @Query(sort: \SmsReconstructedResult.createdAt, order: .reverse)
    private var reconstructedResults: [SmsReconstructedResult]

    @Binding private var timelineJumpDay: HeatmapDayKey?
    @Binding private var timelineCounterpartyJump: String?
    @Binding private var timelineAccountLabelJump: String?
    @State private var searchText = ""
    @State private var directionFilter: TimelineDirectionFilter = .all
    @State private var selectedAccountFilter: TransactionAccountFilter = .all
    @State private var showingManualImport = false
    @State private var selectedReceiptTransaction: Transaction?
    @State private var activeReviewTarget: ReviewSheetTarget?

    init(
        timelineJumpDay: Binding<HeatmapDayKey?> = .constant(nil),
        timelineCounterpartyJump: Binding<String?> = .constant(nil),
        timelineAccountLabelJump: Binding<String?> = .constant(nil)
    ) {
        _timelineJumpDay = timelineJumpDay
        _timelineCounterpartyJump = timelineCounterpartyJump
        _timelineAccountLabelJump = timelineAccountLabelJump
    }

    private var accountLabelsByID: [UUID: String] {
        Dictionary(
            uniqueKeysWithValues: accounts.map { ($0.id, TransactionAccountFilter.displayLabel(for: $0)) }
        )
    }

    private var hasUnassignedTransactions: Bool {
        TransactionAccountFilter.hasUnassignedTransactions(in: transactions)
    }

    private var reviewTransactions: [Transaction] {
        TransactionAccountFilter.filteredTransactions(
            transactions,
            reviewState: .needsReview,
            accountFilter: selectedAccountFilter,
            searchText: searchText
        )
    }

    private var reviewAlerts: [InboxAlert] {
        guard !selectedAccountFilter.isActive, searchText.isEmpty else { return [] }
        let representedTransactionIDs = Set(
            transactions
                .filter { $0.reviewState == .needsReview }
                .map(\.id)
        )
        return alerts.filter { alert in
            let hasRepresentedTransaction = alert.transactionID.map(representedTransactionIDs.contains) ?? false
            return alert.status == .needsReview && !hasRepresentedTransaction
        }
    }

    private var confirmedTransactions: [Transaction] {
        transactions.filter { $0.reviewState == .confirmed }
    }

    private var timelineSections: [TimelineDaySection] {
        let labels = accountLabelsByID
        let entries = confirmedTransactions.map { transaction in
            let resolvedLabel = transaction.accountID.flatMap { labels[$0] } ?? transaction.accountLabel
            return TimelineLedgerEntry(
                id: transaction.id,
                amountMinorUnits: transaction.amountMinorUnits,
                currencyCode: transaction.currencyCode,
                direction: transaction.direction,
                merchant: transaction.merchant,
                accountID: transaction.accountID,
                accountLabel: resolvedLabel,
                occurredAt: transaction.occurredAt
            )
        }
        return TimelineLedgerBuilder.filterAndGroup(
            entries: entries,
            directionFilter: directionFilter,
            accountFilter: selectedAccountFilter,
            searchText: searchText,
            primaryCurrencyCode: primaryCurrency.currentCode
        )
    }

    private var activeLiveAlert: LiveEngineActiveAlert? {
        guard searchText.isEmpty, !selectedAccountFilter.isActive, directionFilter == .all else { return nil }
        return liveEngine?.activeAlert
    }

    private var processingAlerts: [InboxAlert] {
        guard searchText.isEmpty, !selectedAccountFilter.isActive, directionFilter == .all else { return [] }
        return LiveEngineDeduplicator.deduplicatedQueuedAlerts(
            alerts,
            activeAlertID: liveEngine?.activeAlert?.alertID
        )
    }

    private var showPinnedReviewQueue: Bool {
        searchText.isEmpty && (!reviewTransactions.isEmpty || !reviewAlerts.isEmpty)
    }

    private var hasVisibleContent: Bool {
        activeLiveAlert != nil
            || !processingAlerts.isEmpty
            || showPinnedReviewQueue
            || !timelineSections.isEmpty
    }

    private var confirmedTransactionLookup: [UUID: Transaction] {
        Dictionary(uniqueKeysWithValues: confirmedTransactions.map { ($0.id, $0) })
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        filterStripSection
                        pinnedActiveSection
                        timelineBodySection
                    }
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .accessibilityIdentifier("transactions-header")
                .task(id: timelineJumpDay) {
                    await applyTimelineJumpIfNeeded(scrollProxy: scrollProxy)
                }
            }
            .directionBCanvas()
            .navigationTitle("Transactions")
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Counterparty, amount, account…"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingManualImport = true
                    } label: {
                        Label("Add", systemImage: "plus")
                            .labelStyle(.titleAndIcon)
                    }
                    .accessibilityLabel("Add Transaction")
                    .accessibilityIdentifier("import-alert-button")
                }
            }
            .onAppear {
                applyCounterpartyFilterJumpIfNeeded()
                applyAccountLabelFilterJumpIfNeeded()
            }
            .onChange(of: timelineCounterpartyJump) { _, _ in
                applyCounterpartyFilterJumpIfNeeded()
            }
            .onChange(of: timelineAccountLabelJump) { _, _ in
                applyAccountLabelFilterJumpIfNeeded()
            }
            .onChange(of: searchText) { _, newValue in
                if !newValue.isEmpty {
                    timelineJumpDay = nil
                }
            }
            .onChange(of: accounts.map(\.id)) { _, accountIDs in
                if case .account(let selectedID) = selectedAccountFilter,
                    !accountIDs.contains(selectedID)
                {
                    selectedAccountFilter = .all
                }
            }
            .sheet(isPresented: $showingManualImport) {
                ManualAlertImportView()
            }
            .sheet(item: $selectedReceiptTransaction) { transaction in
                VerifiedLedgerReceiptSheet(transaction: transaction)
            }
            .sheet(item: $activeReviewTarget) { target in
                switch target {
                case .reviewCase(let reviewCase, let alert):
                    UnifiedGroundedEditorSheet(
                        entryPoint: .review(
                            reviewCase: reviewCase,
                            sourceAlert: alert,
                            onFinished: {}
                        )
                    )
                case .transactionEdit(let transaction):
                    UnifiedGroundedEditorSheet(
                        entryPoint: .edit(
                            transaction: transaction,
                            sourceAlert: alerts.first { $0.id == transaction.sourceAlertID },
                            onCancel: { activeReviewTarget = nil },
                            onSaved: { activeReviewTarget = nil }
                        )
                    )
                case .alertDetail(let alert):
                    NavigationStack {
                        AlertProcessingDetailView(alert: alert)
                    }
                    .sensitiveSceneCover()
                }
            }
        }
    }

    private var filterStripSection: some View {
        VStack(spacing: 0) {
            filterStrip
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            DirectionBHairlineRule()
        }
        .background(DirectionBColor.canvas)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TimelineDirectionFilter.allCases) { option in
                    filterPill(
                        title: option.title,
                        isSelected: directionFilter == option,
                        identifier: "timeline-filter-dir-\(option.rawValue)"
                    ) {
                        timelineJumpDay = nil
                        directionFilter = option
                    }
                }

                DirectionBHairlineRule(axis: .vertical, color: DirectionBColor.ruleStrong)
                    .frame(height: 16)
                    .padding(.horizontal, 2)

                filterPill(
                    title: "All Accounts",
                    isSelected: selectedAccountFilter == .all,
                    identifier: "timeline-filter-account-all"
                ) {
                    timelineJumpDay = nil
                    selectedAccountFilter = .all
                }

                ForEach(accounts) { account in
                    let filter = TransactionAccountFilter.account(account.id)
                    filterPill(
                        title: TransactionAccountFilter.displayLabel(for: account),
                        isSelected: selectedAccountFilter == filter,
                        identifier: "timeline-filter-account-\(account.id.uuidString.lowercased())"
                    ) {
                        timelineJumpDay = nil
                        selectedAccountFilter = filter
                    }
                }

                if hasUnassignedTransactions {
                    filterPill(
                        title: "Unassigned",
                        isSelected: selectedAccountFilter == .unknown,
                        identifier: "timeline-filter-account-unknown"
                    ) {
                        timelineJumpDay = nil
                        selectedAccountFilter = .unknown
                    }
                }
            }
            .padding(.vertical, 1)
        }
        .accessibilityIdentifier("timeline-filter-strip")
    }

    private func filterPill(
        title: String,
        isSelected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(isSelected ? DirectionBColor.canvas : DirectionBColor.inkMuted)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    isSelected ? DirectionBColor.inkPrimary : DirectionBColor.surface,
                    in: Capsule()
                )
                .overlay {
                    if !isSelected {
                        Capsule()
                            .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                    }
                }
        }
        .buttonStyle(.plain)
        .directionBSingleLineReadout()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private var pinnedActiveSection: some View {
        if activeLiveAlert != nil || !processingAlerts.isEmpty || showPinnedReviewQueue {
            VStack(alignment: .leading, spacing: 12) {
                if let activeLiveAlert {
                    LiveProcessingRow(snapshot: activeLiveAlert) {
                        liveEngine?.presentInspector()
                    }
                    .directionBCard(padding: 12, cornerRadius: DirectionBRadius.row)
                }

                if !processingAlerts.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(processingAlerts.enumerated()), id: \.element.id) { index, alert in
                            Button {
                                timelineJumpDay = nil
                                activeReviewTarget = .alertDetail(alert)
                            } label: {
                                AlertQueueRow(alert: alert)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)

                            if index < processingAlerts.count - 1 {
                                DirectionBHairlineRule()
                            }
                        }
                    }
                    .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
                }

                if showPinnedReviewQueue {
                    pinnedNeedsReviewCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
    }

    private var pinnedNeedsReviewCard: some View {
        let totalCount = reviewTransactions.count + reviewAlerts.count

        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle()
                    .fill(DirectionBColor.vermilion)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)

                Text("NEEDS CONFIRMATION (\(totalCount))")
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(DirectionBColor.vermilion)

                Spacer(minLength: 8)

                Text("Tap to confirm")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(DirectionBColor.vermilionSoft)

            DirectionBHairlineRule()

            ForEach(Array(reviewTransactions.enumerated()), id: \.element.id) { index, transaction in
                Button {
                    timelineJumpDay = nil
                    activeReviewTarget = .transactionEdit(transaction)
                } label: {
                    ReviewTransactionRow(transaction: transaction)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)

                if index < reviewTransactions.count - 1 || !reviewAlerts.isEmpty {
                    DirectionBHairlineRule()
                }
            }

            ForEach(Array(reviewAlerts.enumerated()), id: \.element.id) { index, alert in
                let reviewCase = activeReviewCase(for: alert)
                let preview = reviewPreview(for: alert, reviewCase: reviewCase)
                Button {
                    timelineJumpDay = nil
                    if let reviewCase {
                        activeReviewTarget = .reviewCase(reviewCase, alert)
                    } else {
                        activeReviewTarget = .alertDetail(alert)
                    }
                } label: {
                    NeedsReviewAlertRow(alert: alert, preview: preview)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("needs-review-alert-\(alert.id.uuidString.lowercased())")

                if index < reviewAlerts.count - 1 {
                    DirectionBHairlineRule()
                }
            }
        }
        .background(
            DirectionBColor.surface,
            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
        )
        .accessibilityIdentifier("transactions-needs-review-card")
    }

    @ViewBuilder
    private var timelineBodySection: some View {
        let sections = timelineSections
        let lookup = confirmedTransactionLookup

        if !hasVisibleContent {
            timelineEmptyState
                .padding(.horizontal, 16)
                .padding(.top, 28)
        } else if sections.isEmpty {
            if !searchText.isEmpty || selectedAccountFilter.isActive || directionFilter != .all {
                timelineEmptyState
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        TimelineDateHeaderBand(
                            section: section,
                            isJumpTarget: timelineJumpDay == section.dayKey
                        )
                        .id(section.dayKey)
                        .onTapGesture {
                            timelineJumpDay = nil
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(section.entries.enumerated()), id: \.element.id) { index, entry in
                                TimelineEntryCardRow(
                                    entry: entry,
                                    isEdited: lookup[entry.id]?.isEdited ?? false,
                                    isFirst: index == 0,
                                    isLast: index == section.entries.count - 1,
                                    hasMultipleEntries: section.entries.count > 1
                                ) {
                                    timelineJumpDay = nil
                                    if let transaction = lookup[entry.id] {
                                        selectedReceiptTransaction = transaction
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
            }
            .padding(.top, 12)
        }
    }

    private var timelineEmptyState: some View {
        let isFiltered =
            !searchText.isEmpty || selectedAccountFilter.isActive || directionFilter != .all
        return VStack(spacing: 10) {
            Text(isFiltered ? "No matching transactions" : "No transactions yet")
                .font(DirectionBFont.bodyMedium)
                .foregroundStyle(DirectionBColor.inkPrimary)

            Text(
                isFiltered
                    ? "Try clearing your search, direction, or account filter."
                    : "Transactions appear here automatically once Shortcuts are connected, or tap + Add."
            )
            .font(DirectionBFont.caption)
            .foregroundStyle(DirectionBColor.inkMuted)
            .multilineTextAlignment(.center)

            if isFiltered {
                Button {
                    timelineJumpDay = nil
                    searchText = ""
                    directionFilter = .all
                    selectedAccountFilter = .all
                } label: {
                    Text("Reset Filters")
                        .font(DirectionBFont.monoSmall)
                        .foregroundStyle(DirectionBColor.canvas)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(DirectionBColor.inkPrimary, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .accessibilityIdentifier("reset-account-filter-empty-state")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 16)
        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
    }

    private func applyTimelineJumpIfNeeded(scrollProxy: ScrollViewProxy) async {
        guard let targetDay = timelineJumpDay else { return }
        searchText = ""
        directionFilter = .all
        selectedAccountFilter = .all
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            scrollProxy.scrollTo(targetDay, anchor: .top)
        }
    }

    private func applyCounterpartyFilterJumpIfNeeded() {
        guard let raw = timelineCounterpartyJump?.trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else {
            if timelineCounterpartyJump != nil {
                timelineCounterpartyJump = nil
            }
            return
        }
        timelineJumpDay = nil
        directionFilter = .all
        selectedAccountFilter = .all
        searchText = raw
        timelineCounterpartyJump = nil
    }

    private func applyAccountLabelFilterJumpIfNeeded() {
        guard let raw = timelineAccountLabelJump?.trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else {
            if timelineAccountLabelJump != nil {
                timelineAccountLabelJump = nil
            }
            return
        }
        timelineJumpDay = nil
        directionFilter = .all
        if let matchedAccount = accounts.first(where: {
            TransactionAccountFilter.displayLabel(for: $0)
                .localizedCaseInsensitiveCompare(raw) == .orderedSame
        }) {
            selectedAccountFilter = .account(matchedAccount.id)
            searchText = ""
        } else if raw.localizedCaseInsensitiveCompare("Unassigned") == .orderedSame
            || raw.localizedCaseInsensitiveCompare("Unknown Account") == .orderedSame
            || raw.localizedCaseInsensitiveCompare("Cash / Unassigned") == .orderedSame
        {
            selectedAccountFilter = .unknown
            searchText = ""
        } else {
            selectedAccountFilter = .all
            searchText = raw
        }
        timelineAccountLabelJump = nil
    }

    private func activeReviewCase(for alert: InboxAlert) -> SmsReviewCase? {
        let matching = reviewCases.filter { $0.sourceAlertID == alert.id }
        if let openOrDraft = matching.first(where: { $0.state == .open || $0.state == .draft }) {
            return openOrDraft
        }
        return matching.first(where: { $0.state == .waitingRetry })
    }

    private func reviewPreview(
        for alert: InboxAlert,
        reviewCase: SmsReviewCase? = nil
    ) -> NeedsReviewPreview {
        let resolvedCase = reviewCase ?? activeReviewCase(for: alert)
        let resultJSON = resolvedCase.flatMap { review in
            reconstructedResults.first { $0.operationID == review.currentOperationID }?.semanticResultJSON
        }
        let reasonCodes =
            resolvedCase?.reasonCodesRawValue
            .split(separator: "\n")
            .map(String.init) ?? []
        return NeedsReviewPreview.build(
            alert: alert,
            resultJSON: resultJSON,
            reasonCodes: reasonCodes
        )
    }
}

private struct TimelineDateHeaderBand: View {
    let section: TimelineDaySection
    let isJumpTarget: Bool

    private var headingView: some View {
        Text(isJumpTarget ? "\(section.heading) · JUMPED" : section.heading)
            .font(DirectionBFont.monoBadge)
            .foregroundStyle(isJumpTarget ? DirectionBColor.vermilion : DirectionBColor.inkPrimary)
            .directionBSingleLineReadout()
    }

    private var totalTokens: [(id: String, text: String, color: Color)] {
        var items: [(id: String, text: String, color: Color)] = []
        for total in section.currencyTotals {
            if total.inflowMinorUnits > .zero {
                items.append(
                    (
                        id: "\(total.currencyCode)-in",
                        text: CashFlowFormatters.signedAmount(
                            minorUnits: total.inflowMinorUnits,
                            currencyCode: total.currencyCode,
                            signed: true
                        ),
                        color: DirectionBColor.green
                    )
                )
            }
            if total.outflowMinorUnits > .zero {
                items.append(
                    (
                        id: "\(total.currencyCode)-out",
                        text: CashFlowFormatters.signedAmount(
                            minorUnits: -total.outflowMinorUnits,
                            currencyCode: total.currencyCode,
                            signed: true
                        ),
                        color: DirectionBColor.inkMuted
                    )
                )
            }
        }
        return items
    }

    var body: some View {
        let tokens = totalTokens

        return VStack(spacing: 0) {
            DirectionBHairlineRule()

            HStack(spacing: 0) {
                if isJumpTarget {
                    Rectangle()
                        .fill(DirectionBColor.vermilion)
                        .frame(width: 3)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        headingView
                        Spacer(minLength: 8)
                        HStack(spacing: 10) {
                            ForEach(tokens, id: \.id) { token in
                                Text(token.text)
                                    .foregroundStyle(token.color)
                                    .directionBSingleLineReadout()
                            }
                        }
                        .font(DirectionBFont.monoEyebrow)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        headingView
                        if !tokens.isEmpty {
                            TimelineTotalFlowLayout(horizontalSpacing: 10, verticalSpacing: 2) {
                                ForEach(tokens, id: \.id) { token in
                                    Text(token.text)
                                        .foregroundStyle(token.color)
                                        .directionBSingleLineReadout()
                                }
                            }
                            .font(DirectionBFont.monoEyebrow)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, isJumpTarget ? 13 : 16)
                .padding(.vertical, 8)
            }
            .background(isJumpTarget ? DirectionBColor.vermilionSoft : DirectionBColor.surfaceRecessed)

            DirectionBHairlineRule()
        }
        .accessibilityIdentifier("timeline-day-header-\(section.dayKey.isoString)")
    }
}

private struct TimelineTotalFlowLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    nonisolated func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var measuredWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            measuredWidth = max(measuredWidth, currentX + size.width)
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }

        return CGSize(width: proposal.width ?? measuredWidth, height: currentY + rowHeight)
    }

    nonisolated func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + horizontalSpacing
        }
    }
}

private struct TimelineEntryCardRow: View {
    private static let railWidth: CGFloat = 64

    let entry: TimelineLedgerEntry
    let isEdited: Bool
    let isFirst: Bool
    let isLast: Bool
    let hasMultipleEntries: Bool
    let onTap: () -> Void

    private var isCredit: Bool { entry.direction == .credit }

    private var amountText: String {
        let signed = isCredit ? Decimal(entry.amountMinorUnits) : -Decimal(entry.amountMinorUnits)
        return CashFlowFormatters.signedAmount(
            minorUnits: signed,
            currencyCode: entry.currencyCode,
            signed: true
        )
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    if hasMultipleEntries {
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(isFirst ? Color.clear : DirectionBColor.ruleStrong)
                                .frame(width: 1)
                            Rectangle()
                                .fill(isLast ? Color.clear : DirectionBColor.ruleStrong)
                                .frame(width: 1)
                        }
                        .accessibilityHidden(true)
                    }

                    HStack(spacing: 3) {
                        Circle()
                            .fill(isCredit ? DirectionBColor.green : DirectionBColor.vermilion)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)

                        Text(entry.timeText)
                            .font(DirectionBFont.monoTimestamp)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .directionBSingleLineReadout()
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(
                        DirectionBColor.canvas,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(DirectionBColor.rule, lineWidth: DirectionBRadius.hairline)
                    )
                }
                .frame(minWidth: Self.railWidth)

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.merchant)
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Text(entry.accountLabel)
                                .font(DirectionBFont.monoEyebrow)
                                .foregroundStyle(DirectionBColor.inkMuted)
                                .lineLimit(1)

                            if isEdited {
                                Text("EDITED")
                                    .font(DirectionBFont.monoEyebrow)
                                    .foregroundStyle(DirectionBColor.inkMuted)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        DirectionBColor.surfaceRecessed,
                                        in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    )
                                    .directionBSingleLineReadout()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(amountText)
                        .font(DirectionBFont.tabularMono(.footnote, weight: .semibold))
                        .foregroundStyle(isCredit ? DirectionBColor.green : DirectionBColor.inkPrimary)
                        .directionBSingleLineReadout()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.row)
                .padding(.vertical, 4)
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.merchant), \(entry.accountLabel), \(amountText), \(entry.timeText)")
        .accessibilityIdentifier("timeline-entry-\(entry.id.uuidString.lowercased())")
    }
}

private struct NeedsReviewPreview {
    let headline: String
    let subtitle: String
    let amountText: String?
    let direction: String?
    let counterparty: String?
    let accountReference: String?
    let reasonTitle: String
    let isDuplicateWarning: Bool

    static func build(
        alert: InboxAlert,
        resultJSON: String?,
        reasonCodes: [String]
    ) -> NeedsReviewPreview {
        let proposal = SmsReviewProjection.parse(resultJSON: resultJSON, source: alert.rawBody)
        let retained = SmsReviewProjection.parseRetainedEvidence(
            resultJSON: resultJSON,
            analysisJSON: nil,
            operationConfigurationJSON: nil,
            source: alert.rawBody,
            fallbackPrimaryCurrency: PrimaryCurrencySettings.currentCode,
            fallbackReceiptTimestamp: alert.receivedAt,
            fallbackReceiptProvenance: "platform_received"
        )

        let amountMinorUnits = proposal?.amountMinorUnits ?? retained.slmFields[.amount]?.normalizedAmount?.minorUnits
        let currency = proposal?.currency ?? retained.slmFields[.amount]?.normalizedAmount?.currency
        let amountText: String? =
            if let amountMinorUnits, let currency {
                CurrencyFormatter.string(minorUnits: amountMinorUnits, currencyCode: currency)
            } else {
                nil
            }

        let direction = proposal?.direction ?? retained.slmFields[.direction]?.normalizedDirection?.rawValue
        let counterparty = proposal?.counterparty ?? retained.slmFields[.counterparty]?.normalizedCounterparty
        let accountReference = proposal?.accountReference ?? retained.slmFields[.account]?.normalizedAccount
        let trimmedSender = alert.sender.trimmingCharacters(in: .whitespacesAndNewlines)

        let headline: String
        if let counterparty, !counterparty.isEmpty {
            headline = counterparty
        } else if !trimmedSender.isEmpty {
            headline = trimmedSender
        } else {
            headline = "Saved alert"
        }

        let timestamp = alert.receivedAt.formatted(date: .abbreviated, time: .shortened)
        let subtitle: String
        if let counterparty, !counterparty.isEmpty, !trimmedSender.isEmpty {
            subtitle = "\(trimmedSender) · \(timestamp)"
        } else if let accountReference, !accountReference.isEmpty {
            let formattedAccount =
                accountReference.contains("@")
                ? accountReference
                : "••\(accountReference.suffix(4))"
            subtitle = "\(formattedAccount) · \(timestamp)"
        } else {
            subtitle = timestamp
        }

        let primaryCode = reasonCodes.first ?? alert.lastErrorCode
        let isDuplicateWarning =
            proposal?.duplicateStatus == "possible_duplicate"
            || reasonCodes.contains("duplicate_possible")
            || alert.lastErrorCode == "duplicate_possible"
        let reasonTitle = conciseReason(for: primaryCode)

        return NeedsReviewPreview(
            headline: headline,
            subtitle: subtitle,
            amountText: amountText,
            direction: direction,
            counterparty: counterparty,
            accountReference: accountReference,
            reasonTitle: reasonTitle,
            isDuplicateWarning: isDuplicateWarning
        )
    }

    private static func conciseReason(for code: String?) -> String {
        guard let code, !code.isEmpty else {
            return "Tap to review saved alert"
        }
        switch code {
        case "account_resolution_unresolved":
            return "Confirm account to save"
        case "account_resolution_ambiguous":
            return "Choose matching account"
        case "duplicate_possible":
            return "Possible duplicate within 5 minutes"
        case "duplicate_already_persisted":
            return "Already saved"
        default:
            return AlertProcessingDiagnostics.presentation(for: code).title
        }
    }
}

private struct NeedsReviewAlertRow: View {
    let alert: InboxAlert
    let preview: NeedsReviewPreview

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(preview.headline)
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .lineLimit(1)

                    if let amountText = preview.amountText {
                        Text("· \(amountText)")
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .directionBSingleLineReadout()
                    }
                }

                Text(preview.reasonTitle)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DirectionBColor.vermilion)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        var parts = ["Needs review", preview.headline]
        if let amountText = preview.amountText {
            parts.append(amountText)
        }
        parts.append(preview.reasonTitle)
        return parts.joined(separator: ", ")
    }
}

private struct ReviewTransactionRow: View {
    let transaction: Transaction

    private var amountString: String {
        CurrencyFormatter.string(
            minorUnits: transaction.amountMinorUnits,
            currencyCode: transaction.currencyCode
        )
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(transaction.merchant)
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                    .lineLimit(1)

                Text(transaction.ownerReviewReason)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.vermilion)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(amountString)
                .font(DirectionBFont.tabularMono(.footnote, weight: .semibold))
                .foregroundStyle(DirectionBColor.inkPrimary)
                .directionBSingleLineReadout()

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DirectionBColor.vermilion)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Needs review, \(transaction.merchant), \(amountString), \(transaction.ownerReviewReason)")
        .accessibilityIdentifier("review-required-transaction-\(transaction.id.uuidString.lowercased())")
    }
}

extension Transaction {
    var ownerReviewReason: String {
        let merchantNeedsReview =
            merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || merchant.localizedCaseInsensitiveCompare("Unknown Merchant") == .orderedSame
            || merchant.localizedCaseInsensitiveCompare("Unknown Counterparty") == .orderedSame
        let dateNeedsReview = dateEvidenceText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true

        return switch (merchantNeedsReview, dateNeedsReview) {
        case (true, true):
            "Counterparty and date need confirmation; alert time was used"
        case (true, false):
            "Counterparty needs confirmation"
        case (false, true):
            "Date needs confirmation; alert time was used"
        case (false, false):
            "Confirm the details before saving"
        }
    }
}

private struct LiveProcessingRow: View {
    let snapshot: LiveEngineActiveAlert
    let onInspect: () -> Void

    private var titleText: String {
        let sender = snapshot.trimmedSender
        return sender.isEmpty ? "Processing" : "Processing · \(sender)"
    }

    var body: some View {
        Button(action: onInspect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    PulsingVermilionDot(size: 7)

                    Text(titleText)
                        .font(DirectionBFont.sectionTitle)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    Text("Details →")
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(DirectionBColor.vermilion)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            DirectionBColor.vermilionSoft,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                        )
                        .directionBSingleLineReadout()
                }

                Text(snapshot.body)
                    .font(DirectionBFont.monoToken)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    Text(snapshot.stageSummary)
                    Spacer(minLength: 8)
                    Text("100% On-device")
                }
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(titleText), \(snapshot.stageSummary)")
        .accessibilityHint("Opens Syncing Alerts")
        .accessibilityIdentifier("transactions-live-processing-row")
    }
}

private struct AlertQueueRow: View {
    let alert: InboxAlert

    private var title: String {
        switch alert.status {
        case .pending:
            "Saved for local retry"
        case .processing:
            "Processing on this iPhone"
        case .needsReview:
            "Needs review"
        default:
            "Saved alert"
        }
    }

    private var detail: String {
        if let code = alert.lastErrorCode {
            return AlertProcessingDiagnostics.presentation(for: code).title
        }
        return "Saved on this iPhone"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: alert.status == .needsReview ? "exclamationmark.bubble.fill" : "clock.fill")
                .foregroundStyle(alert.status == .needsReview ? DirectionBColor.vermilion : DirectionBColor.inkMuted)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Text(detail)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
            }
            Spacer()
        }
    }
}
