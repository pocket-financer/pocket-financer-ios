import Foundation
import SwiftUI

nonisolated enum AlertProcessingMode: String, CaseIterable, Identifiable, Sendable {
    case manual
    case dailyPrompt = "daily_prompt"
    case instant

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual:
            "Manual"
        case .dailyPrompt:
            "Daily"
        case .instant:
            "Instant"
        }
    }

    var summaryDescription: String {
        switch self {
        case .manual:
            "Incoming alerts wait quietly on this iPhone until you tap Sync on Home."
        case .dailyPrompt:
            "Incoming alerts wait quietly until your daily prompt time. If alerts are waiting, "
                + "Pocket Financer posts one reminder with a Sync Now action."
        case .instant:
            "Runs on-device extraction as soon as a Shortcut alert arrives. If iOS pauses background "
                + "work while locked, the alert stays queued for Home Sync."
        }
    }
}

nonisolated struct AlertProcessingSnapshot: Equatable, Hashable, Sendable {
    let mode: AlertProcessingMode
    let dailyHour: Int
    let dailyMinute: Int

    func formattedDailyTime(
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let date = dailyTimeDate(calendar: calendar)
        return formatter.string(from: date)
    }

    func dailyTimeDate(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Date {
        var components = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        components.hour = dailyHour
        components.minute = dailyMinute
        components.second = 0
        return calendar.date(from: components) ?? referenceDate
    }
}

nonisolated enum AlertProcessingSettings {
    static let modeKey = "alertProcessingMode"
    static let dailyHourKey = "alertProcessingDailyHour"
    static let dailyMinuteKey = "alertProcessingDailyMinute"
    static let defaultMode: AlertProcessingMode = .manual
    static let defaultDailyHour = 21
    static let defaultDailyMinute = 0

    static func mode(from rawValue: String?) -> AlertProcessingMode {
        guard let rawValue else { return defaultMode }
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return AlertProcessingMode(rawValue: normalized) ?? defaultMode
    }

    static func clampedHour(_ hour: Int) -> Int {
        min(max(hour, 0), 23)
    }

    static func clampedMinute(_ minute: Int) -> Int {
        min(max(minute, 0), 59)
    }

    static func snapshot(
        storedMode: String?,
        storedHour: Int?,
        storedMinute: Int?
    ) -> AlertProcessingSnapshot {
        AlertProcessingSnapshot(
            mode: mode(from: storedMode),
            dailyHour: clampedHour(storedHour ?? defaultDailyHour),
            dailyMinute: clampedMinute(storedMinute ?? defaultDailyMinute)
        )
    }

    static func snapshot(in defaults: UserDefaults = .standard) -> AlertProcessingSnapshot {
        snapshot(
            storedMode: defaults.string(forKey: modeKey),
            storedHour: defaults.object(forKey: dailyHourKey) as? Int,
            storedMinute: defaults.object(forKey: dailyMinuteKey) as? Int
        )
    }

    static var currentMode: AlertProcessingMode { snapshot().mode }

    static func setMode(_ mode: AlertProcessingMode, in defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: modeKey)
    }

    static func setDailyTime(
        hour: Int,
        minute: Int,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(clampedHour(hour), forKey: dailyHourKey)
        defaults.set(clampedMinute(minute), forKey: dailyMinuteKey)
    }

    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: modeKey)
        defaults.removeObject(forKey: dailyHourKey)
        defaults.removeObject(forKey: dailyMinuteKey)
    }

    static func nextDailyTriggerDate(
        after referenceDate: Date = .now,
        hour: Int,
        minute: Int,
        calendar: Calendar = .current
    ) -> Date {
        let targetHour = clampedHour(hour)
        let targetMinute = clampedMinute(minute)
        let matching = DateComponents(hour: targetHour, minute: targetMinute, second: 0)
        if let nextDate = calendar.nextDate(
            after: referenceDate,
            matching: matching,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) {
            return nextDate
        }
        return referenceDate.addingTimeInterval(86_400)
    }

    static func nextDailyTriggerDate(
        after referenceDate: Date = .now,
        in defaults: UserDefaults = .standard,
        calendar: Calendar = .current
    ) -> Date {
        let current = snapshot(in: defaults)
        return nextDailyTriggerDate(
            after: referenceDate,
            hour: current.dailyHour,
            minute: current.dailyMinute,
            calendar: calendar
        )
    }
}

@propertyWrapper
struct AlertProcessingState: DynamicProperty {
    @AppStorage(AlertProcessingSettings.modeKey)
    private var storedMode = AlertProcessingSettings.defaultMode.rawValue
    @AppStorage(AlertProcessingSettings.dailyHourKey)
    private var storedHour = AlertProcessingSettings.defaultDailyHour
    @AppStorage(AlertProcessingSettings.dailyMinuteKey)
    private var storedMinute = AlertProcessingSettings.defaultDailyMinute

    var wrappedValue: AlertProcessingSnapshot {
        AlertProcessingSettings.snapshot(
            storedMode: storedMode,
            storedHour: storedHour,
            storedMinute: storedMinute
        )
    }

    var projectedValue: Self { self }

    func setMode(_ mode: AlertProcessingMode) {
        storedMode = mode.rawValue
        AlertProcessingSettings.setMode(mode)
    }

    func setDailyTime(hour: Int, minute: Int) {
        let clampedHour = AlertProcessingSettings.clampedHour(hour)
        let clampedMinute = AlertProcessingSettings.clampedMinute(minute)
        storedHour = clampedHour
        storedMinute = clampedMinute
        AlertProcessingSettings.setDailyTime(hour: clampedHour, minute: clampedMinute)
    }
}
