import Foundation
import XCTest

@testable import PocketFinancer

final class AlertProcessingSettingsTests: XCTestCase {
    func testDefaultsAndRoundTripPersistenceForAllModesAndMidnightTime() throws {
        let suiteName = "PocketFinancerTests.AlertProcessing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AlertProcessingSettings.snapshot(in: defaults)
        XCTAssertEqual(initial.mode, .manual)
        XCTAssertEqual(initial.dailyHour, 21)
        XCTAssertEqual(initial.dailyMinute, 0)

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let formatted =
            initial
            .formattedDailyTime(calendar: utcCalendar, locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
        XCTAssertEqual(formatted, "9:00 PM")

        for mode in AlertProcessingMode.allCases {
            AlertProcessingSettings.setMode(mode, in: defaults)
            XCTAssertEqual(AlertProcessingSettings.snapshot(in: defaults).mode, mode)
        }
        XCTAssertEqual(AlertProcessingMode.dailyPrompt.rawValue, "daily_prompt")

        defaults.set("  DAILY_PROMPT ", forKey: AlertProcessingSettings.modeKey)
        XCTAssertEqual(AlertProcessingSettings.snapshot(in: defaults).mode, .dailyPrompt)

        defaults.set("unknown_mode", forKey: AlertProcessingSettings.modeKey)
        XCTAssertEqual(AlertProcessingSettings.snapshot(in: defaults).mode, .manual)

        // Midnight (00:00) must persist distinctly from missing keys (which default to 21:00).
        AlertProcessingSettings.setDailyTime(hour: 0, minute: 0, in: defaults)
        let midnight = AlertProcessingSettings.snapshot(in: defaults)
        XCTAssertEqual(midnight.dailyHour, 0)
        XCTAssertEqual(midnight.dailyMinute, 0)

        // Out-of-range values clamp safely.
        AlertProcessingSettings.setDailyTime(hour: 29, minute: 75, in: defaults)
        let clampedHigh = AlertProcessingSettings.snapshot(in: defaults)
        XCTAssertEqual(clampedHigh.dailyHour, 23)
        XCTAssertEqual(clampedHigh.dailyMinute, 59)

        AlertProcessingSettings.setDailyTime(hour: -4, minute: -10, in: defaults)
        let clampedLow = AlertProcessingSettings.snapshot(in: defaults)
        XCTAssertEqual(clampedLow.dailyHour, 0)
        XCTAssertEqual(clampedLow.dailyMinute, 0)

        AlertProcessingSettings.reset(in: defaults)
        let afterReset = AlertProcessingSettings.snapshot(in: defaults)
        XCTAssertEqual(afterReset.mode, .manual)
        XCTAssertEqual(afterReset.dailyHour, 21)
        XCTAssertEqual(afterReset.dailyMinute, 0)
    }

    func testNextDailyTriggerDateHandlesSameDayRolloverMonthBoundaryAndDST() throws {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))

        // Before target time today -> fires today.
        let beforeTarget = try XCTUnwrap(
            utcCalendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 20, minute: 59, second: 30))
        )
        let sameDay = AlertProcessingSettings.nextDailyTriggerDate(
            after: beforeTarget,
            hour: 21,
            minute: 0,
            calendar: utcCalendar
        )
        let sameDayComponents = utcCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: sameDay
        )
        XCTAssertEqual(sameDayComponents.year, 2026)
        XCTAssertEqual(sameDayComponents.month, 8)
        XCTAssertEqual(sameDayComponents.day, 15)
        XCTAssertEqual(sameDayComponents.hour, 21)
        XCTAssertEqual(sameDayComponents.minute, 0)
        XCTAssertEqual(sameDayComponents.second, 0)

        // Exact target minute -> rolls to tomorrow.
        let exactTarget = try XCTUnwrap(
            utcCalendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 21, minute: 0, second: 0))
        )
        let rolledTomorrow = AlertProcessingSettings.nextDailyTriggerDate(
            after: exactTarget,
            hour: 21,
            minute: 0,
            calendar: utcCalendar
        )
        let tomorrowComponents = utcCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: rolledTomorrow
        )
        XCTAssertEqual(tomorrowComponents.day, 16)
        XCTAssertEqual(tomorrowComponents.hour, 21)
        XCTAssertEqual(tomorrowComponents.minute, 0)

        // Month boundary rollover (Aug 31 22:15 -> Sep 1 08:30).
        let endOfAugust = try XCTUnwrap(
            utcCalendar.date(from: DateComponents(year: 2026, month: 8, day: 31, hour: 22, minute: 15))
        )
        let septemberMorning = AlertProcessingSettings.nextDailyTriggerDate(
            after: endOfAugust,
            hour: 8,
            minute: 30,
            calendar: utcCalendar
        )
        let sepComponents = utcCalendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: septemberMorning
        )
        XCTAssertEqual(sepComponents.month, 9)
        XCTAssertEqual(sepComponents.day, 1)
        XCTAssertEqual(sepComponents.hour, 8)
        XCTAssertEqual(sepComponents.minute, 30)

        // DST spring-forward day in America/New_York (2026-03-08 02:30 does not exist -> advances safely).
        var nyCalendar = Calendar(identifier: .gregorian)
        nyCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let beforeSpringForward = try XCTUnwrap(
            nyCalendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 1, minute: 0))
        )
        let dstTrigger = AlertProcessingSettings.nextDailyTriggerDate(
            after: beforeSpringForward,
            hour: 2,
            minute: 30,
            calendar: nyCalendar
        )
        XCTAssertGreaterThan(dstTrigger, beforeSpringForward)
    }
}
