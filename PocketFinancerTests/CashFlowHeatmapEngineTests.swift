import Foundation
import XCTest

@testable import PocketFinancer

final class CashFlowHeatmapEngineTests: XCTestCase {
    private var fixedCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    func testPercentileThresholdsUseP28P58P84AndResistOutliers() {
        let values: [Decimal] = [0, 200, 300, 400, 500, 600, 700, 800, 900, 1200, 50_000]
        let thresholds = HeatmapPercentileThresholds.compute(from: values)

        XCTAssertEqual(thresholds?.p28, 400)
        XCTAssertEqual(thresholds?.p58, 700)
        XCTAssertEqual(thresholds?.p84, 1200)

        XCTAssertEqual(thresholds?.level(for: 0), 0)
        XCTAssertEqual(thresholds?.level(for: 300), 1)
        XCTAssertEqual(thresholds?.level(for: 600), 2)
        XCTAssertEqual(thresholds?.level(for: 900), 3)
        XCTAssertEqual(thresholds?.level(for: 1500), 4)
        XCTAssertEqual(thresholds?.level(for: 50_000), 4)
        XCTAssertNil(HeatmapPercentileThresholds.compute(from: [0, -100]))
    }

    func testEmptyDayOneStateBuildsTrailingTwelveWeekWindowWithCleanMonthBreaks() throws {
        let calendar = fixedCalendar
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12)))

        let model = CashFlowHeatmapModel.build(
            items: [],
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(model.todayKey, HeatmapDayKey(year: 2026, month: 12, day: 4))
        XCTAssertEqual(model.monthBlocks.map(\.shortLabel), ["SEP", "OCT", "NOV", "DEC"])
        XCTAssertFalse(model.showsCurrencySelector)

        let totalRenderedDays =
            model.monthBlocks
            .flatMap(\.weeks)
            .flatMap(\.days)
            .compactMap { $0 }
            .count
        XCTAssertGreaterThanOrEqual(totalRenderedDays, 84)

        let sepFirstWeek = try XCTUnwrap(model.monthBlocks.first?.weeks.first)
        XCTAssertNil(sepFirstWeek.days[0])
        XCTAssertEqual(sepFirstWeek.days[1], HeatmapDayKey(year: 2026, month: 9, day: 1))
        XCTAssertEqual(model.cellVisual(for: model.todayKey, mode: .out), .empty)
    }

    func testJanuaryCrossingIncludesTwoDigitYearSuffix() throws {
        let calendar = fixedCalendar
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))

        let model = CashFlowHeatmapModel.build(
            items: [],
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(model.monthBlocks.map(\.shortLabel), ["OCT", "NOV", "DEC", "JAN '26"])
    }

    func testOutInAndNetModesHandleDivergingScalesAndBalancedDay() throws {
        let calendar = fixedCalendar
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 18)))
        let d1 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10)))
        let d2 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 10)))
        let d3 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10)))

        let items = [
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 100_000,
                currencyCode: "INR",
                direction: .credit,
                merchant: "Payroll",
                accountLabel: "HDFC ··4821",
                occurredAt: d1,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 40_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Rent",
                accountLabel: "HDFC ··4821",
                occurredAt: d1,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 50_000,
                currencyCode: "INR",
                direction: .credit,
                merchant: "Refund",
                accountLabel: "HDFC ··4821",
                occurredAt: d2,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 50_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Transfer",
                accountLabel: "HDFC ··4821",
                occurredAt: d2,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 20_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Groceries",
                accountLabel: "ICICI ··9012",
                occurredAt: d3,
                calendar: calendar
            ),
        ]

        let model = CashFlowHeatmapModel.build(
            items: items,
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )

        let day1 = HeatmapDayKey(year: 2026, month: 12, day: 1)
        let day2 = HeatmapDayKey(year: 2026, month: 12, day: 2)
        let day3 = HeatmapDayKey(year: 2026, month: 12, day: 3)

        XCTAssertEqual(model.cellVisual(for: day1, mode: .net), .inflow(level: 4))
        XCTAssertEqual(model.cellVisual(for: day2, mode: .net), .balanced)
        XCTAssertEqual(model.cellVisual(for: day3, mode: .net), .outflow(level: 4))
        XCTAssertEqual(model.cellVisual(for: day3, mode: .inflow), .empty)
    }

    func testMultiCurrencyIsolationNeverBlendsAcrossCurrencies() throws {
        let calendar = fixedCalendar
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12)))

        let items = [
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 50_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Coffee",
                accountLabel: "HDFC ··4821",
                occurredAt: today,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 25_000,
                currencyCode: "USD",
                direction: .debit,
                merchant: "Cloud Host",
                accountLabel: "US Card ··1001",
                occurredAt: today,
                calendar: calendar
            ),
        ]

        let inrModel = CashFlowHeatmapModel.build(
            items: items,
            primaryCurrencyCode: "INR",
            selectedCurrencyCode: nil,
            today: today,
            calendar: calendar
        )
        XCTAssertTrue(inrModel.showsCurrencySelector)
        XCTAssertEqual(inrModel.availableCurrencies, ["INR", "USD"])
        XCTAssertEqual(inrModel.activeCurrencyCode, "INR")
        let inrReadout = inrModel.heroReadout(for: nil, mode: .out, calendar: calendar)
        XCTAssertEqual(inrReadout.outflowMinorUnits, 50_000)

        let usdModel = CashFlowHeatmapModel.build(
            items: items,
            primaryCurrencyCode: "INR",
            selectedCurrencyCode: "USD",
            today: today,
            calendar: calendar
        )
        XCTAssertEqual(usdModel.activeCurrencyCode, "USD")
        let usdReadout = usdModel.heroReadout(for: nil, mode: .out, calendar: calendar)
        XCTAssertEqual(usdReadout.outflowMinorUnits, 25_000)
    }

    func testMonthlyStatementAggregatesTopMerchantsAndAccountSplitsIncludingUnassigned() throws {
        let calendar = fixedCalendar
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12)))
        let dec1 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10)))

        let items = [
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 340_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Rent",
                accountLabel: "HDFC ··4821",
                occurredAt: dec1,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 14_500_000,
                currencyCode: "INR",
                direction: .credit,
                merchant: "Payroll",
                accountLabel: "HDFC ··4821",
                occurredAt: dec1,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 64_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Coffee",
                accountLabel: nil,
                occurredAt: today,
                calendar: calendar
            ),
        ]

        let model = CashFlowHeatmapModel.build(
            items: items,
            knownAccountLabels: ["HDFC ··4821", "SBI ··1104"],
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )

        let statement = model.monthlyStatement(for: HeatmapMonthKey(year: 2026, month: 12), calendar: calendar)
        XCTAssertEqual(statement.outflowMinorUnits, 404_000)
        XCTAssertEqual(statement.inflowMinorUnits, 14_500_000)
        XCTAssertEqual(statement.netMinorUnits, 14_500_000 - 404_000)
        XCTAssertEqual(statement.transactionCount, 3)
        XCTAssertEqual(statement.topOutflowMerchants.map(\.merchant), ["Rent", "Coffee"])
        XCTAssertEqual(statement.accountSplits.map(\.label), ["HDFC ··4821", "Unassigned", "SBI ··1104"])
    }

    func testActivitySelectionAndCompactFormatters() throws {
        let calendar = fixedCalendar
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 18)))
        let earlier = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9)))

        let items = [
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 64_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Morning Coffee",
                accountLabel: "HDFC ··4821",
                occurredAt: earlier,
                calendar: calendar
            ),
            HeatmapTransactionItem(
                id: UUID(),
                amountMinorUnits: 129_000,
                currencyCode: "INR",
                direction: .debit,
                merchant: "Evening Market",
                accountLabel: "ICICI ··9012",
                occurredAt: today,
                calendar: calendar
            ),
        ]

        let model = CashFlowHeatmapModel.build(
            items: items,
            primaryCurrencyCode: "INR",
            today: today,
            calendar: calendar
        )

        let emptyDay = HeatmapDayKey(year: 2026, month: 12, day: 1)
        XCTAssertTrue(model.activityItems(for: emptyDay).isEmpty)
        XCTAssertEqual(
            model.activityItems(for: model.todayKey).map(\.merchant),
            ["Evening Market", "Morning Coffee"]
        )
        XCTAssertEqual(CashFlowFormatters.shortDayLabel(for: model.todayKey, calendar: calendar), "4 Dec")
        XCTAssertEqual(
            CashFlowFormatters.compactAmount(minorUnits: 15_000_000, currencyCode: "INR"),
            "₹1.5L"
        )
        XCTAssertEqual(
            CashFlowFormatters.compactAmount(minorUnits: 7_190_000, currencyCode: "INR"),
            "₹71.9k"
        )
        XCTAssertEqual(
            CashFlowFormatters.compactAmount(minorUnits: 150_000_000, currencyCode: "USD"),
            "$1.5M"
        )
    }
}
