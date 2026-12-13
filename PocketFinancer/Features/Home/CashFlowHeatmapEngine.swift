import Foundation

nonisolated enum HeatmapMode: String, CaseIterable, Identifiable, Sendable {
    case out
    case inflow
    case net

    var id: String { rawValue }

    var title: String {
        switch self {
        case .out:
            "Out"
        case .inflow:
            "In"
        case .net:
            "Net"
        }
    }
}

nonisolated struct HeatmapDayKey: Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(date: Date, calendar: Calendar = .current) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = components.year ?? 2026
        self.month = components.month ?? 1
        self.day = components.day ?? 1
    }

    init?(isoString: String) {
        let parts = isoString.split(separator: "-")
        guard
            parts.count == 3,
            let year = Int(parts[0]),
            let month = Int(parts[1]),
            let day = Int(parts[2]),
            (1...12).contains(month),
            (1...31).contains(day)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    var monthKey: HeatmapMonthKey {
        HeatmapMonthKey(year: year, month: month)
    }

    func date(in calendar: Calendar = .current) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    static func < (lhs: HeatmapDayKey, rhs: HeatmapDayKey) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

nonisolated struct HeatmapMonthKey: Hashable, Comparable, Identifiable, Sendable {
    let year: Int
    let month: Int

    var id: String {
        String(format: "%04d-%02d", year, month)
    }

    func shortLabel(includeYearOnJanuary: Bool) -> String {
        let monthCode = Self.shortMonthCodes[max(0, min(month - 1, 11))]
        if includeYearOnJanuary && month == 1 {
            return String(format: "%@ '%02d", monthCode, year % 100)
        }
        return monthCode
    }

    func fullLabel(calendar: Calendar = .current) -> String {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else {
            return "\(Self.shortMonthCodes[max(0, min(month - 1, 11))]) \(year)"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    var headerLabel: String {
        "\(Self.shortMonthCodes[max(0, min(month - 1, 11))]) \(year)"
    }

    func nextMonth() -> HeatmapMonthKey {
        month == 12 ? HeatmapMonthKey(year: year + 1, month: 1) : HeatmapMonthKey(year: year, month: month + 1)
    }

    static func < (lhs: HeatmapMonthKey, rhs: HeatmapMonthKey) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.month < rhs.month
    }

    private static let shortMonthCodes = [
        "JAN", "FEB", "MAR", "APR", "MAY", "JUN",
        "JUL", "AUG", "SEP", "OCT", "NOV", "DEC",
    ]
}

nonisolated struct HeatmapTransactionItem: Equatable, Identifiable, Sendable {
    let id: UUID
    let amountMinorUnits: Int64
    let currencyCode: String
    let direction: TransactionDirection
    let merchant: String
    let accountLabel: String?
    let occurredAt: Date
    let dayKey: HeatmapDayKey

    init(
        id: UUID,
        amountMinorUnits: Int64,
        currencyCode: String,
        direction: TransactionDirection,
        merchant: String,
        accountLabel: String?,
        occurredAt: Date,
        calendar: Calendar = .current
    ) {
        self.id = id
        self.amountMinorUnits = amountMinorUnits
        self.currencyCode = currencyCode
        self.direction = direction
        self.merchant = merchant
        self.accountLabel = accountLabel
        self.occurredAt = occurredAt
        self.dayKey = HeatmapDayKey(date: occurredAt, calendar: calendar)
    }
}

nonisolated struct HeatmapDaySummary: Equatable, Sendable {
    let dayKey: HeatmapDayKey
    let inflowMinorUnits: Decimal
    let outflowMinorUnits: Decimal
    let transactionCount: Int
    let items: [HeatmapTransactionItem]

    var netMinorUnits: Decimal { inflowMinorUnits - outflowMinorUnits }
}

nonisolated struct HeatmapPercentileThresholds: Equatable, Sendable {
    let p28: Decimal
    let p58: Decimal
    let p84: Decimal

    static func compute(from values: [Decimal]) -> HeatmapPercentileThresholds? {
        let sorted = values.filter { $0 > .zero }.sorted()
        guard !sorted.isEmpty else { return nil }

        func quantile(_ percentile: Double) -> Decimal {
            let rawIndex = Int(floor(percentile * Double(sorted.count)))
            let clampedIndex = min(sorted.count - 1, max(0, rawIndex))
            return sorted[clampedIndex]
        }

        return HeatmapPercentileThresholds(
            p28: quantile(0.28),
            p58: quantile(0.58),
            p84: quantile(0.84)
        )
    }

    func level(for value: Decimal) -> Int {
        guard value > .zero else { return 0 }
        if value <= p28 { return 1 }
        if value <= p58 { return 2 }
        if value <= p84 { return 3 }
        return 4
    }
}

nonisolated enum HeatmapCellVisual: Equatable, Sendable {
    case empty
    case outflow(level: Int)
    case inflow(level: Int)
    case balanced
}

nonisolated struct HeatmapWeekColumn: Equatable, Identifiable, Sendable {
    let id: String
    let days: [HeatmapDayKey?]
}

nonisolated struct HeatmapMonthBlock: Equatable, Identifiable, Sendable {
    let id: String
    let monthKey: HeatmapMonthKey
    let shortLabel: String
    let fullLabel: String
    let weeks: [HeatmapWeekColumn]
}

nonisolated struct MerchantOutflowTotal: Equatable, Identifiable, Sendable {
    let merchant: String
    let amountMinorUnits: Decimal

    var id: String { merchant }
}

nonisolated struct AccountCashFlowSplit: Equatable, Identifiable, Sendable {
    let label: String
    let transactionCount: Int
    let outflowMinorUnits: Decimal
    let inflowMinorUnits: Decimal

    var id: String { label }
}

nonisolated struct MonthlyStatementSummary: Equatable, Identifiable, Sendable {
    let monthKey: HeatmapMonthKey
    let fullLabel: String
    let currencyCode: String
    let outflowMinorUnits: Decimal
    let inflowMinorUnits: Decimal
    let transactionCount: Int
    let topOutflowMerchants: [MerchantOutflowTotal]
    let accountSplits: [AccountCashFlowSplit]

    var id: String { "\(monthKey.id)-\(currencyCode)" }
    var netMinorUnits: Decimal { inflowMinorUnits - outflowMinorUnits }
}

nonisolated struct HeatmapHeroReadout: Equatable, Sendable {
    let contextLabel: String
    let modeLabel: String
    let primaryAmountText: String
    let isPrimaryPositiveGreen: Bool
    let inflowMinorUnits: Decimal
    let outflowMinorUnits: Decimal
    let isSelectedDay: Bool
}

nonisolated struct CashFlowHeatmapModel: Equatable, Sendable {
    let activeCurrencyCode: String
    let availableCurrencies: [String]
    let todayKey: HeatmapDayKey
    let yesterdayKey: HeatmapDayKey
    let currentMonthKey: HeatmapMonthKey
    let monthBlocks: [HeatmapMonthBlock]
    let dayMap: [HeatmapDayKey: HeatmapDaySummary]
    let recentActivity: [HeatmapTransactionItem]
    let outThresholds: HeatmapPercentileThresholds?
    let inThresholds: HeatmapPercentileThresholds?
    let netPosThresholds: HeatmapPercentileThresholds?
    let netNegThresholds: HeatmapPercentileThresholds?
    let allKnownAccountLabels: [String]

    var showsCurrencySelector: Bool { availableCurrencies.count > 1 }

    static func build(
        items: [HeatmapTransactionItem],
        knownAccountLabels: [String] = [],
        primaryCurrencyCode: String,
        selectedCurrencyCode: String? = nil,
        today: Date = .now,
        calendar: Calendar = .current
    ) -> CashFlowHeatmapModel {
        let normalizedPrimary =
            PrimaryCurrencySettings.normalizedSupportedCode(primaryCurrencyCode)
            ?? PrimaryCurrencySettings.defaultCode

        var currencySet: Set<String> = []
        for item in items {
            currencySet.insert(normalizedCurrency(item.currencyCode, fallback: normalizedPrimary))
        }

        let availableCurrencies: [String]
        if currencySet.isEmpty {
            availableCurrencies = [normalizedPrimary]
        } else {
            var ordered: [String] = []
            if currencySet.contains(normalizedPrimary) {
                ordered.append(normalizedPrimary)
            }
            let remaining = currencySet.filter { $0 != normalizedPrimary }.sorted()
            ordered.append(contentsOf: remaining)
            availableCurrencies = ordered
        }

        let activeCurrencyCode: String
        if let selectedCurrencyCode {
            let normalizedSelected = normalizedCurrency(selectedCurrencyCode, fallback: normalizedPrimary)
            activeCurrencyCode =
                availableCurrencies.contains(normalizedSelected)
                ? normalizedSelected
                : availableCurrencies[0]
        } else {
            activeCurrencyCode = availableCurrencies[0]
        }

        let currencyItems =
            items
            .filter { normalizedCurrency($0.currencyCode, fallback: normalizedPrimary) == activeCurrencyCode }
            .sorted { lhs, rhs in
                if lhs.occurredAt != rhs.occurredAt {
                    return lhs.occurredAt > rhs.occurredAt
                }
                return lhs.id.uuidString > rhs.id.uuidString
            }

        var groupedByDay: [HeatmapDayKey: (inflow: Decimal, outflow: Decimal, items: [HeatmapTransactionItem])] = [:]
        for item in currencyItems {
            var bucket = groupedByDay[item.dayKey] ?? (inflow: .zero, outflow: .zero, items: [])
            switch item.direction {
            case .credit:
                bucket.inflow += Decimal(item.amountMinorUnits)
            case .debit:
                bucket.outflow += Decimal(item.amountMinorUnits)
            }
            bucket.items.append(item)
            groupedByDay[item.dayKey] = bucket
        }

        var dayMap: [HeatmapDayKey: HeatmapDaySummary] = [:]
        for (dayKey, bucket) in groupedByDay {
            dayMap[dayKey] = HeatmapDaySummary(
                dayKey: dayKey,
                inflowMinorUnits: bucket.inflow,
                outflowMinorUnits: bucket.outflow,
                transactionCount: bucket.items.count,
                items: bucket.items
            )
        }

        let todayKey = HeatmapDayKey(date: today, calendar: calendar)
        let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let yesterdayKey = HeatmapDayKey(date: yesterdayDate, calendar: calendar)
        let windowAnchorDate = calendar.date(byAdding: .day, value: -83, to: today) ?? today
        let windowStartMonth = HeatmapDayKey(date: windowAnchorDate, calendar: calendar).monthKey
        let earliestTxMonth = currencyItems.map(\.dayKey.monthKey).min() ?? windowStartMonth
        let startMonth = min(windowStartMonth, earliestTxMonth)
        let latestTxDay = currencyItems.map(\.dayKey).max() ?? todayKey
        let endDay = max(todayKey, latestTxDay)
        let monthBlocks = buildMonthBlocks(
            from: startMonth,
            through: endDay,
            calendar: calendar
        )

        let dayValues = Array(dayMap.values)
        let outThresholds = HeatmapPercentileThresholds.compute(from: dayValues.map(\.outflowMinorUnits))
        let inThresholds = HeatmapPercentileThresholds.compute(from: dayValues.map(\.inflowMinorUnits))
        let netPosThresholds = HeatmapPercentileThresholds.compute(
            from: dayValues.map { max(.zero, $0.inflowMinorUnits - $0.outflowMinorUnits) }
        )
        let netNegThresholds = HeatmapPercentileThresholds.compute(
            from: dayValues.map { max(.zero, $0.outflowMinorUnits - $0.inflowMinorUnits) }
        )

        return CashFlowHeatmapModel(
            activeCurrencyCode: activeCurrencyCode,
            availableCurrencies: availableCurrencies,
            todayKey: todayKey,
            yesterdayKey: yesterdayKey,
            currentMonthKey: todayKey.monthKey,
            monthBlocks: monthBlocks,
            dayMap: dayMap,
            recentActivity: Array(currencyItems.prefix(5)),
            outThresholds: outThresholds,
            inThresholds: inThresholds,
            netPosThresholds: netPosThresholds,
            netNegThresholds: netNegThresholds,
            allKnownAccountLabels: knownAccountLabels
        )
    }

    func cellVisual(for dayKey: HeatmapDayKey, mode: HeatmapMode) -> HeatmapCellVisual {
        guard let summary = dayMap[dayKey], summary.transactionCount > 0 else {
            return .empty
        }
        switch mode {
        case .out:
            let level = outThresholds?.level(for: summary.outflowMinorUnits) ?? 0
            return level == 0 ? .empty : .outflow(level: level)
        case .inflow:
            let level = inThresholds?.level(for: summary.inflowMinorUnits) ?? 0
            return level == 0 ? .empty : .inflow(level: level)
        case .net:
            let net = summary.netMinorUnits
            if net == .zero {
                return .balanced
            }
            if net > .zero {
                let level = netPosThresholds?.level(for: net) ?? 0
                return level == 0 ? .empty : .inflow(level: level)
            }
            let level = netNegThresholds?.level(for: -net) ?? 0
            return level == 0 ? .empty : .outflow(level: level)
        }
    }

    func heroReadout(
        for selectedDay: HeatmapDayKey?,
        mode: HeatmapMode,
        calendar: Calendar = .current
    ) -> HeatmapHeroReadout {
        let contextLabel: String
        let inflow: Decimal
        let outflow: Decimal

        if let selectedDay {
            contextLabel = CashFlowFormatters.dayHeading(
                for: selectedDay,
                todayKey: todayKey,
                yesterdayKey: yesterdayKey,
                calendar: calendar
            )
            let summary = dayMap[selectedDay]
            inflow = summary?.inflowMinorUnits ?? .zero
            outflow = summary?.outflowMinorUnits ?? .zero
        } else {
            contextLabel = "\(currentMonthKey.headerLabel) · THIS MONTH"
            let monthTotals = monthlyStatement(for: currentMonthKey, calendar: calendar)
            inflow = monthTotals.inflowMinorUnits
            outflow = monthTotals.outflowMinorUnits
        }

        let modeLabel: String
        let primaryAmountText: String
        let isPrimaryPositiveGreen: Bool

        switch mode {
        case .out:
            modeLabel = "Outflow"
            primaryAmountText = CashFlowFormatters.signedAmount(
                minorUnits: -outflow,
                currencyCode: activeCurrencyCode,
                signed: outflow > .zero
            )
            isPrimaryPositiveGreen = false
        case .inflow:
            modeLabel = "Inflow"
            primaryAmountText = CashFlowFormatters.signedAmount(
                minorUnits: inflow,
                currencyCode: activeCurrencyCode,
                signed: inflow > .zero
            )
            isPrimaryPositiveGreen = true
        case .net:
            modeLabel = "Net cash flow"
            let net = inflow - outflow
            primaryAmountText = CashFlowFormatters.signedAmount(
                minorUnits: net,
                currencyCode: activeCurrencyCode,
                signed: net != .zero
            )
            isPrimaryPositiveGreen = net > .zero
        }

        return HeatmapHeroReadout(
            contextLabel: contextLabel,
            modeLabel: modeLabel,
            primaryAmountText: primaryAmountText,
            isPrimaryPositiveGreen: isPrimaryPositiveGreen,
            inflowMinorUnits: inflow,
            outflowMinorUnits: outflow,
            isSelectedDay: selectedDay != nil
        )
    }

    func activityItems(for selectedDay: HeatmapDayKey?) -> [HeatmapTransactionItem] {
        if let selectedDay {
            return dayMap[selectedDay]?.items ?? []
        }
        return recentActivity
    }

    func monthlyStatement(
        for monthKey: HeatmapMonthKey,
        calendar: Calendar = .current
    ) -> MonthlyStatementSummary {
        var inflow: Decimal = .zero
        var outflow: Decimal = .zero
        var count = 0
        var byMerchant: [String: Decimal] = [:]
        var byAccount: [String: (outflow: Decimal, inflow: Decimal, count: Int)] = [:]

        for label in allKnownAccountLabels {
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, byAccount[trimmed] == nil {
                byAccount[trimmed] = (outflow: .zero, inflow: .zero, count: 0)
            }
        }

        for (dayKey, summary) in dayMap where dayKey.monthKey == monthKey {
            inflow += summary.inflowMinorUnits
            outflow += summary.outflowMinorUnits
            count += summary.transactionCount

            for item in summary.items {
                let amount = Decimal(item.amountMinorUnits)
                if item.direction == .debit {
                    let merchantName = item.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
                    let resolvedMerchant = merchantName.isEmpty ? "Unknown Counterparty" : merchantName
                    byMerchant[resolvedMerchant, default: .zero] += amount
                }

                let rawLabel = item.accountLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let accountKey = rawLabel.isEmpty ? "Unassigned" : rawLabel
                var accountBucket = byAccount[accountKey] ?? (outflow: .zero, inflow: .zero, count: 0)
                if item.direction == .debit {
                    accountBucket.outflow += amount
                } else {
                    accountBucket.inflow += amount
                }
                accountBucket.count += 1
                byAccount[accountKey] = accountBucket
            }
        }

        let topMerchants =
            byMerchant
            .map { MerchantOutflowTotal(merchant: $0.key, amountMinorUnits: $0.value) }
            .sorted { lhs, rhs in
                if lhs.amountMinorUnits != rhs.amountMinorUnits {
                    return lhs.amountMinorUnits > rhs.amountMinorUnits
                }
                return lhs.merchant < rhs.merchant
            }
            .prefix(5)

        let accountSplits =
            byAccount
            .map { label, bucket in
                AccountCashFlowSplit(
                    label: label,
                    transactionCount: bucket.count,
                    outflowMinorUnits: bucket.outflow,
                    inflowMinorUnits: bucket.inflow
                )
            }
            .sorted { lhs, rhs in
                if lhs.transactionCount != rhs.transactionCount {
                    return lhs.transactionCount > rhs.transactionCount
                }
                let lhsVolume = lhs.outflowMinorUnits + lhs.inflowMinorUnits
                let rhsVolume = rhs.outflowMinorUnits + rhs.inflowMinorUnits
                if lhsVolume != rhsVolume {
                    return lhsVolume > rhsVolume
                }
                return lhs.label < rhs.label
            }

        return MonthlyStatementSummary(
            monthKey: monthKey,
            fullLabel: monthKey.fullLabel(calendar: calendar),
            currencyCode: activeCurrencyCode,
            outflowMinorUnits: outflow,
            inflowMinorUnits: inflow,
            transactionCount: count,
            topOutflowMerchants: Array(topMerchants),
            accountSplits: accountSplits
        )
    }

    private static func normalizedCurrency(_ rawCode: String, fallback: String) -> String {
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trimmed.isEmpty ? fallback : trimmed
    }

    private static func buildMonthBlocks(
        from startMonth: HeatmapMonthKey,
        through endDay: HeatmapDayKey,
        calendar: Calendar
    ) -> [HeatmapMonthBlock] {
        var blocks: [HeatmapMonthBlock] = []
        var cursor = startMonth
        let endMonth = endDay.monthKey

        while cursor <= endMonth {
            let firstOfMonth = calendar.date(from: DateComponents(year: cursor.year, month: cursor.month, day: 1))
            let totalDaysInMonth = firstOfMonth.flatMap { calendar.range(of: .day, in: .month, for: $0)?.count } ?? 30
            let lastDay = cursor == endMonth ? min(endDay.day, totalDaysInMonth) : totalDaysInMonth
            let weekday = firstOfMonth.map { calendar.component(.weekday, from: $0) } ?? 2
            let firstMondayBasedDow = (weekday + 5) % 7

            var weeks: [HeatmapWeekColumn] = []
            var column: [HeatmapDayKey?] = Array(repeating: nil, count: 7)

            for day in 1...max(1, lastDay) {
                let dow = (firstMondayBasedDow + day - 1) % 7
                if day > 1 && dow == 0 {
                    weeks.append(HeatmapWeekColumn(id: "\(cursor.id)-w\(weeks.count)", days: column))
                    column = Array(repeating: nil, count: 7)
                }
                column[dow] = HeatmapDayKey(year: cursor.year, month: cursor.month, day: day)
            }
            weeks.append(HeatmapWeekColumn(id: "\(cursor.id)-w\(weeks.count)", days: column))

            let isYearCrossing = !blocks.isEmpty
            blocks.append(
                HeatmapMonthBlock(
                    id: cursor.id,
                    monthKey: cursor,
                    shortLabel: cursor.shortLabel(includeYearOnJanuary: isYearCrossing),
                    fullLabel: cursor.fullLabel(calendar: calendar),
                    weeks: weeks
                )
            )
            cursor = cursor.nextMonth()
        }

        return blocks
    }
}

nonisolated enum CashFlowFormatters {
    static func signedAmount(
        minorUnits: Decimal,
        currencyCode: String,
        signed: Bool
    ) -> String {
        let absUnits = minorUnits < .zero ? -minorUnits : minorUnits
        let formattedAbs = wholeOrDecimalCurrencyString(minorUnits: absUnits, currencyCode: currencyCode)
        if signed {
            if minorUnits > .zero {
                return "+\(formattedAbs)"
            }
            if minorUnits < .zero {
                return "−\(formattedAbs)"
            }
            return formattedAbs
        }
        return minorUnits < .zero ? "−\(formattedAbs)" : formattedAbs
    }

    static func compactAmount(
        minorUnits: Decimal,
        currencyCode: String,
        signed: Bool = false
    ) -> String {
        let code = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let scale = CurrencyFormatter.supportedScales[code] ?? 2
        let divisor = pow10(scale)
        let absUnits = minorUnits < .zero ? -minorUnits : minorUnits
        let majorDouble = NSDecimalNumber(decimal: absUnits / divisor).doubleValue

        let signPrefix: String
        if signed {
            if minorUnits > .zero {
                signPrefix = "+"
            } else if minorUnits < .zero {
                signPrefix = "−"
            } else {
                signPrefix = ""
            }
        } else {
            signPrefix = minorUnits < .zero ? "−" : ""
        }

        let symbol = currencyPrefix(for: code)
        if code == "INR" {
            if majorDouble >= 100_000 {
                return String(format: "%@%@%.1fL", signPrefix, symbol, majorDouble / 100_000.0)
            }
            if majorDouble >= 1_000 {
                return String(format: "%@%@%.1fk", signPrefix, symbol, majorDouble / 1_000.0)
            }
        } else {
            if majorDouble >= 1_000_000 {
                return String(format: "%@%@%.1fM", signPrefix, symbol, majorDouble / 1_000_000.0)
            }
            if majorDouble >= 1_000 {
                return String(format: "%@%@%.1fk", signPrefix, symbol, majorDouble / 1_000.0)
            }
        }
        return "\(signPrefix)\(wholeOrDecimalCurrencyString(minorUnits: absUnits, currencyCode: code))"
    }

    static func dayHeading(
        for dayKey: HeatmapDayKey,
        todayKey: HeatmapDayKey,
        yesterdayKey: HeatmapDayKey,
        calendar: Calendar = .current
    ) -> String {
        let baseHeading = formattedWeekdayDayMonth(for: dayKey, calendar: calendar)
        if dayKey == todayKey {
            return "TODAY · \(baseHeading)"
        }
        if dayKey == yesterdayKey {
            return "YESTERDAY · \(baseHeading)"
        }
        return baseHeading
    }

    static func shortDayLabel(for dayKey: HeatmapDayKey, calendar: Calendar = .current) -> String {
        guard let date = dayKey.date(in: calendar) else {
            return dayKey.isoString
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }

    static func activityTimestamp(
        for item: HeatmapTransactionItem,
        todayKey: HeatmapDayKey,
        calendar: Calendar = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = item.dayKey == todayKey ? "HH:mm" : "MM-dd HH:mm"
        return formatter.string(from: item.occurredAt)
    }

    private static func formattedWeekdayDayMonth(for dayKey: HeatmapDayKey, calendar: Calendar) -> String {
        guard let date = dayKey.date(in: calendar) else {
            return dayKey.isoString
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE dd MMM"
        return formatter.string(from: date).uppercased()
    }

    private static func wholeOrDecimalCurrencyString(minorUnits: Decimal, currencyCode: String) -> String {
        let code = currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let scale = CurrencyFormatter.supportedScales[code] ?? 2
        let divisor = pow10(scale)
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.locale = Locale(identifier: code == "INR" ? "en_IN" : Locale.current.identifier)
        let major = NSDecimalNumber(decimal: minorUnits / divisor)
        var fractionDigits = 0
        if scale > 0 {
            let integral = NSDecimalNumber(decimal: (minorUnits / divisor).rounded(scale: 0))
            fractionDigits = major.compare(integral) == .orderedSame ? 0 : scale
        }
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter.string(from: major) ?? "\(code) \(major)"
    }

    private static func pow10(_ exponent: Int) -> Decimal {
        guard exponent > 0 else { return 1 }
        var result: Decimal = 1
        for _ in 0..<exponent {
            result *= 10
        }
        return result
    }

    private static func currencyPrefix(for code: String) -> String {
        switch code {
        case "INR":
            "₹"
        case "USD":
            "$"
        case "EUR":
            "€"
        case "GBP":
            "£"
        case "JPY":
            "¥"
        case "AUD":
            "A$"
        case "CAD":
            "C$"
        case "SGD":
            "S$"
        default:
            "\(code) "
        }
    }
}

extension Decimal {
    fileprivate nonisolated func rounded(scale: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }
}
