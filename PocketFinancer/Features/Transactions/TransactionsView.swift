import Foundation
import SwiftData
import SwiftUI

struct TransactionsView: View {
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query(sort: \InboxAlert.createdAt, order: .reverse) private var alerts: [InboxAlert]
    @Query(sort: \SmsReviewCase.updatedAt, order: .reverse) private var reviewCases: [SmsReviewCase]
    @Query(sort: \SmsReconstructedResult.createdAt, order: .reverse)
    private var reconstructedResults: [SmsReconstructedResult]
    @Binding private var timelineJumpDay: HeatmapDayKey?
    @State private var searchText = ""
    @State private var selectedAccountFilter: TransactionAccountFilter = .all
    @State private var showingManualImport = false

    init(timelineJumpDay: Binding<HeatmapDayKey?> = .constant(nil)) {
        _timelineJumpDay = timelineJumpDay
    }

    private var shouldShowAccountFilter: Bool {
        selectedAccountFilter.isActive
            || TransactionAccountFilter.shouldShowFilter(
                accounts: accounts,
                transactions: transactions
            )
    }

    private var accountFilterOptions: [TransactionAccountFilterOption] {
        TransactionAccountFilter.options(accounts: accounts, transactions: transactions)
    }

    private var reviewTransactions: [Transaction] {
        TransactionAccountFilter.filteredTransactions(
            transactions,
            reviewState: .needsReview,
            accountFilter: selectedAccountFilter,
            searchText: searchText
        )
    }

    private var confirmedTransactions: [Transaction] {
        TransactionAccountFilter.filteredTransactions(
            transactions,
            reviewState: .confirmed,
            accountFilter: selectedAccountFilter,
            searchText: searchText
        )
    }

    private var reviewAlerts: [InboxAlert] {
        guard !selectedAccountFilter.isActive else { return [] }
        let representedTransactionIDs = Set(
            transactions
                .filter { $0.reviewState == .needsReview }
                .map(\.id)
        )
        return alerts.filter { alert in
            let hasRepresentedTransaction = alert.transactionID.map(representedTransactionIDs.contains) ?? false
            guard alert.status == .needsReview && !hasRepresentedTransaction else { return false }
            guard !searchText.isEmpty else { return true }
            let preview = reviewPreview(for: alert)
            return alert.sender.localizedCaseInsensitiveContains(searchText)
                || (preview.counterparty?.localizedCaseInsensitiveContains(searchText) ?? false)
                || (preview.accountReference?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var activeLiveAlert: LiveEngineActiveAlert? {
        guard searchText.isEmpty, !selectedAccountFilter.isActive else { return nil }
        return liveEngine?.activeAlert
    }

    private var processingAlerts: [InboxAlert] {
        guard searchText.isEmpty, !selectedAccountFilter.isActive else { return [] }
        return LiveEngineDeduplicator.deduplicatedQueuedAlerts(
            alerts,
            activeAlertID: liveEngine?.activeAlert?.alertID
        )
    }

    private var hasVisibleContent: Bool {
        activeLiveAlert != nil
            || !reviewTransactions.isEmpty
            || !reviewAlerts.isEmpty
            || !processingAlerts.isEmpty
            || !confirmedTransactions.isEmpty
    }

    private var confirmedDayGroups: [TransactionDayGroup] {
        TransactionDayGroup.build(from: confirmedTransactions)
    }

    private var emptyState: TransactionEmptyState {
        TransactionAccountFilter.emptyState(
            accountFilter: selectedAccountFilter,
            searchText: searchText,
            accounts: accounts
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if !hasVisibleContent {
                    EmptyStateView(
                        systemImage: "text.document",
                        title: emptyState.title,
                        detail: emptyState.detail,
                        actionTitle: emptyState.actionTitle,
                        actionAccessibilityIdentifier: "reset-account-filter-empty-state",
                        action: selectedAccountFilter.isActive
                            ? { selectedAccountFilter = .all }
                            : nil
                    )
                } else {
                    ScrollViewReader { scrollProxy in
                        List {
                            if let activeLiveAlert {
                                Section("Processing") {
                                    LiveProcessingRow(snapshot: activeLiveAlert) {
                                        liveEngine?.presentInspector()
                                    }
                                }
                            }

                            if !processingAlerts.isEmpty {
                                Section(activeLiveAlert == nil ? "Processing" : "Queued") {
                                    ForEach(processingAlerts) { alert in
                                        NavigationLink {
                                            AlertProcessingDetailView(alert: alert)
                                        } label: {
                                            AlertQueueRow(alert: alert)
                                        }
                                    }
                                }
                            }

                            if !reviewTransactions.isEmpty || !reviewAlerts.isEmpty {
                                Section("Needs Review") {
                                    ForEach(reviewTransactions) { transaction in
                                        NavigationLink {
                                            TransactionDetailView(transaction: transaction)
                                        } label: {
                                            ReviewTransactionRow(transaction: transaction)
                                        }
                                    }

                                    ForEach(reviewAlerts) { alert in
                                        let reviewCase = activeReviewCase(for: alert)
                                        let preview = reviewPreview(for: alert, reviewCase: reviewCase)
                                        NavigationLink {
                                            if let reviewCase {
                                                ReviewCorrectionView(
                                                    reviewCase: reviewCase,
                                                    sourceAlert: alert
                                                )
                                            } else {
                                                AlertProcessingDetailView(alert: alert)
                                            }
                                        } label: {
                                            NeedsReviewAlertRow(alert: alert, preview: preview)
                                        }
                                        .accessibilityIdentifier(
                                            "needs-review-alert-\(alert.id.uuidString.lowercased())"
                                        )
                                    }
                                }
                            }

                            if !confirmedDayGroups.isEmpty {
                                ForEach(confirmedDayGroups) { group in
                                    Section {
                                        ForEach(group.transactions) { transaction in
                                            NavigationLink {
                                                TransactionDetailView(transaction: transaction)
                                            } label: {
                                                TransactionRow(transaction: transaction)
                                            }
                                        }
                                    } header: {
                                        TimelineJumpDateHeader(
                                            dayKey: group.dayKey,
                                            isJumpTarget: timelineJumpDay == group.dayKey
                                        )
                                        .id(group.dayKey)
                                    }
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .onAppear {
                            applyTimelineJumpIfNeeded(scrollProxy: scrollProxy)
                        }
                        .onChange(of: timelineJumpDay) { _, _ in
                            applyTimelineJumpIfNeeded(scrollProxy: scrollProxy)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if selectedAccountFilter.isActive {
                    activeFilterBanner
                }
            }
            .navigationTitle("Transactions")
            .searchable(text: $searchText, prompt: "Merchant or account")
            .toolbar {
                if shouldShowAccountFilter {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Picker("Filter by Account", selection: $selectedAccountFilter) {
                                ForEach(accountFilterOptions) { option in
                                    Label(option.title, systemImage: option.systemImage)
                                        .tag(option.filter)
                                }
                            }
                        } label: {
                            Label(
                                "Filter by Account",
                                systemImage: selectedAccountFilter.isActive
                                    ? "line.3.horizontal.decrease.circle.fill"
                                    : "line.3.horizontal.decrease.circle"
                            )
                        }
                        .tint(selectedAccountFilter.isActive ? .accentColor : nil)
                        .accessibilityIdentifier("account-filter-menu")
                        .accessibilityValue(
                            selectedAccountFilter.activeLabel(accounts: accounts) ?? "All Accounts"
                        )
                    }
                }

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingManualImport = true
                    } label: {
                        Label("Import Alert", systemImage: "plus")
                    }
                    .accessibilityIdentifier("import-alert-button")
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
        }
    }

    private var activeFilterBanner: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: selectedAccountFilter.activeSystemImage(accounts: accounts))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                Text(selectedAccountFilter.activeLabel(accounts: accounts) ?? "Account")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Button {
                    selectedAccountFilter = .all
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear account filter")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("clear-account-filter-button")
            }
            .padding(.leading, 12)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.accentColor.opacity(0.3), lineWidth: 1)
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("active-account-filter-pill")

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func applyTimelineJumpIfNeeded(scrollProxy: ScrollViewProxy) {
        guard let targetDay = timelineJumpDay else { return }
        searchText = ""
        selectedAccountFilter = .all
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.easeOut(duration: 0.2)) {
                scrollProxy.scrollTo(targetDay, anchor: .top)
            }
        }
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
        HStack(alignment: .top, spacing: 12) {
            Image(
                systemName: preview.isDuplicateWarning
                    ? "doc.on.doc.fill"
                    : "exclamationmark.bubble.fill"
            )
            .foregroundStyle(.orange)
            .frame(width: 24)
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(preview.headline)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let amountText = preview.amountText {
                        Text(amountText)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(preview.direction == "credit" ? Color.green : Color.primary)
                    } else {
                        Text("Review")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(.orange.opacity(0.14), in: Capsule())
                    }
                }

                Text(preview.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(preview.reasonTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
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

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(transaction.merchant)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(
                        CurrencyFormatter.string(
                            minorUnits: transaction.amountMinorUnits,
                            currencyCode: transaction.currencyCode
                        )
                    )
                    .font(.headline.monospacedDigit())
                }

                Text(transaction.accountLabel ?? "Unknown account")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(transaction.ownerReviewReason)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Review required, \(transaction.merchant), "
                + "\(CurrencyFormatter.string(minorUnits: transaction.amountMinorUnits, currencyCode: transaction.currencyCode)), "
                + "account \(transaction.accountLabel ?? "unknown"), \(transaction.ownerReviewReason)"
        )
        .accessibilityIdentifier("review-required-transaction-\(transaction.id.uuidString.lowercased())")
    }
}

extension Transaction {
    var ownerReviewReason: String {
        let merchantNeedsReview =
            merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || merchant.localizedCaseInsensitiveCompare("Unknown Merchant") == .orderedSame
        let dateNeedsReview = dateEvidenceText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true

        return switch (merchantNeedsReview, dateNeedsReview) {
        case (true, true):
            "Model merchant and date outputs were empty; receipt time was used"
        case (true, false):
            "Model merchant or counterparty output was empty"
        case (false, true):
            "Model date output was empty; the SMS receipt time was used"
        case (false, false):
            "Confirm the extracted details before completing review"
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
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(titleText), \(snapshot.stageSummary)")
        .accessibilityHint("Opens Live Engine Inspector")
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
        return "Evidence is retained locally"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: alert.status == .needsReview ? "exclamationmark.bubble.fill" : "clock.fill")
                .foregroundStyle(alert.status == .needsReview ? .orange : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

private struct TransactionDayGroup: Identifiable {
    let dayKey: HeatmapDayKey
    let transactions: [Transaction]

    var id: HeatmapDayKey { dayKey }

    static func build(from transactions: [Transaction], calendar: Calendar = .current) -> [TransactionDayGroup] {
        var grouped: [HeatmapDayKey: [Transaction]] = [:]
        var orderedKeys: [HeatmapDayKey] = []

        for transaction in transactions {
            let dayKey = HeatmapDayKey(date: transaction.occurredAt, calendar: calendar)
            if grouped[dayKey] == nil {
                orderedKeys.append(dayKey)
            }
            grouped[dayKey, default: []].append(transaction)
        }

        return orderedKeys
            .sorted(by: >)
            .map { key in
                TransactionDayGroup(
                    dayKey: key,
                    transactions: (grouped[key] ?? []).sorted { $0.occurredAt > $1.occurredAt }
                )
            }
    }
}

private struct TimelineJumpDateHeader: View {
    let dayKey: HeatmapDayKey
    let isJumpTarget: Bool

    private var titleText: String {
        let todayKey = HeatmapDayKey(date: .now)
        let yesterdayDate = Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now
        let yesterdayKey = HeatmapDayKey(date: yesterdayDate)
        let base = CashFlowFormatters.dayHeading(
            for: dayKey,
            todayKey: todayKey,
            yesterdayKey: yesterdayKey
        )
        return isJumpTarget ? "\(base) · JUMPED" : base
    }

    var body: some View {
        HStack(spacing: 0) {
            if isJumpTarget {
                Rectangle()
                    .fill(DirectionBColor.vermilion)
                    .frame(width: 3)
            }

            Text(titleText)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(isJumpTarget ? DirectionBColor.vermilion : DirectionBColor.inkMuted)
                .padding(.horizontal, isJumpTarget ? 10 : 0)
                .padding(.vertical, isJumpTarget ? 6 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(isJumpTarget ? DirectionBColor.vermilionSoft : Color.clear)
        .accessibilityIdentifier("timeline-day-header-\(dayKey.isoString)")
    }
}
