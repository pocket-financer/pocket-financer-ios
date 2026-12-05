import Foundation

nonisolated enum TimelineDirectionFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case out
    case inflow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            "All"
        case .out:
            "Out"
        case .inflow:
            "In"
        }
    }

    func matches(_ direction: TransactionDirection) -> Bool {
        switch self {
        case .all:
            true
        case .out:
            direction == .debit
        case .inflow:
            direction == .credit
        }
    }
}

nonisolated struct TimelineLedgerEntry: Equatable, Identifiable, Sendable {
    let id: UUID
    let amountMinorUnits: Int64
    let currencyCode: String
    let direction: TransactionDirection
    let merchant: String
    let accountID: UUID?
    let accountLabel: String
    let occurredAt: Date
    let dayKey: HeatmapDayKey
    let timeText: String

    init(
        id: UUID,
        amountMinorUnits: Int64,
        currencyCode: String,
        direction: TransactionDirection,
        merchant: String,
        accountID: UUID?,
        accountLabel: String?,
        occurredAt: Date,
        calendar: Calendar = .current
    ) {
        self.id = id
        self.amountMinorUnits = amountMinorUnits
        self.currencyCode = currencyCode
        self.direction = direction
        self.merchant = merchant
        self.accountID = accountID
        let trimmedLabel = accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.accountLabel = trimmedLabel.isEmpty ? "Unassigned" : trimmedLabel
        self.occurredAt = occurredAt
        self.dayKey = HeatmapDayKey(date: occurredAt, calendar: calendar)

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        self.timeText = formatter.string(from: occurredAt)
    }
}

nonisolated struct TimelineCurrencyDayTotal: Equatable, Identifiable, Sendable {
    let currencyCode: String
    let inflowMinorUnits: Decimal
    let outflowMinorUnits: Decimal

    var id: String { currencyCode }
}

nonisolated struct TimelineDaySection: Equatable, Identifiable, Sendable {
    let dayKey: HeatmapDayKey
    let heading: String
    let currencyTotals: [TimelineCurrencyDayTotal]
    let entries: [TimelineLedgerEntry]

    var id: HeatmapDayKey { dayKey }
}

nonisolated enum TimelineLedgerBuilder {
    static func filterAndGroup(
        entries: [TimelineLedgerEntry],
        directionFilter: TimelineDirectionFilter,
        accountFilter: TransactionAccountFilter,
        searchText: String,
        primaryCurrencyCode: String,
        today: Date = .now,
        calendar: Calendar = .current
    ) -> [TimelineDaySection] {
        let normalizedPrimary =
            PrimaryCurrencySettings.normalizedSupportedCode(primaryCurrencyCode)
            ?? PrimaryCurrencySettings.defaultCode
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        let filtered = entries.filter { entry in
            guard directionFilter.matches(entry.direction) else { return false }
            guard accountFilter.matches(accountID: entry.accountID) else { return false }
            guard !trimmedQuery.isEmpty else { return true }
            return matchesSearch(entry: entry, query: trimmedQuery)
        }

        var grouped: [HeatmapDayKey: [TimelineLedgerEntry]] = [:]
        for entry in filtered {
            grouped[entry.dayKey, default: []].append(entry)
        }

        let todayKey = HeatmapDayKey(date: today, calendar: calendar)
        let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let yesterdayKey = HeatmapDayKey(date: yesterdayDate, calendar: calendar)

        return grouped.keys
            .sorted(by: >)
            .map { dayKey in
                let sortedEntries = (grouped[dayKey] ?? []).sorted { lhs, rhs in
                    if lhs.occurredAt != rhs.occurredAt {
                        return lhs.occurredAt > rhs.occurredAt
                    }
                    return lhs.id.uuidString > rhs.id.uuidString
                }

                var buckets: [String: (inflow: Decimal, outflow: Decimal)] = [:]
                for entry in sortedEntries {
                    let trimmedCode = entry.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    let code = trimmedCode.isEmpty ? normalizedPrimary : trimmedCode
                    var bucket = buckets[code] ?? (inflow: .zero, outflow: .zero)
                    if entry.direction == .credit {
                        bucket.inflow += Decimal(entry.amountMinorUnits)
                    } else {
                        bucket.outflow += Decimal(entry.amountMinorUnits)
                    }
                    buckets[code] = bucket
                }

                let orderedCurrencies = buckets.keys.sorted { lhs, rhs in
                    if lhs == normalizedPrimary { return true }
                    if rhs == normalizedPrimary { return false }
                    return lhs < rhs
                }
                let currencyTotals = orderedCurrencies.map { code in
                    let bucket = buckets[code] ?? (inflow: .zero, outflow: .zero)
                    return TimelineCurrencyDayTotal(
                        currencyCode: code,
                        inflowMinorUnits: bucket.inflow,
                        outflowMinorUnits: bucket.outflow
                    )
                }

                let heading = CashFlowFormatters.dayHeading(
                    for: dayKey,
                    todayKey: todayKey,
                    yesterdayKey: yesterdayKey,
                    calendar: calendar
                )

                return TimelineDaySection(
                    dayKey: dayKey,
                    heading: heading,
                    currencyTotals: currencyTotals,
                    entries: sortedEntries
                )
            }
    }

    private static func matchesSearch(entry: TimelineLedgerEntry, query: String) -> Bool {
        if entry.merchant.localizedCaseInsensitiveContains(query) {
            return true
        }
        if entry.accountLabel.localizedCaseInsensitiveContains(query) {
            return true
        }
        let formattedAmount = CurrencyFormatter.string(
            minorUnits: entry.amountMinorUnits,
            currencyCode: entry.currencyCode
        )
        if formattedAmount.localizedCaseInsensitiveContains(query) {
            return true
        }
        let plainMajor = CurrencyFormatter.editableMajorUnits(
            minorUnits: entry.amountMinorUnits,
            currencyCode: entry.currencyCode
        )
        return plainMajor.localizedCaseInsensitiveContains(query)
    }
}
