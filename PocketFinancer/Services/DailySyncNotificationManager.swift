import Foundation
import UserNotifications

nonisolated struct DailySyncNotificationPayload: Equatable, Sendable {
    let title: String
    let body: String
    let categoryIdentifier: String?
}

@MainActor
protocol DailySyncNotificationCenterClient {
    func setNotificationCategories(_ categories: Set<UNNotificationCategory>)
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
    func removeAllPendingNotificationRequests()
    func removeAllDeliveredNotifications()
}

@MainActor
struct LiveUserNotificationCenterClient: DailySyncNotificationCenterClient {
    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        center.setNotificationCategories(categories)
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await center.requestAuthorization(options: options)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func removeAllPendingNotificationRequests() {
        center.removeAllPendingNotificationRequests()
    }

    func removeAllDeliveredNotifications() {
        center.removeAllDeliveredNotifications()
    }
}

@MainActor
enum DailySyncNotificationManager {
    nonisolated static let categoryIdentifier = "DAILY_SYNC_PROMPT"
    nonisolated static let syncNowActionIdentifier = "SYNC_NOW_ACTION"
    nonisolated static let dailyPromptRequestID = "pocketfinancer.daily-sync-prompt"
    nonisolated static let syncSummaryNotificationID = "pocketfinancer.sync-summary"
    nonisolated static let syncUnavailableNotificationID = "pocketfinancer.sync-unavailable"
    nonisolated static let instantOutcomeNotificationIDPrefix = "pocketfinancer.instant-outcome."

    nonisolated static func shouldScheduleDailyPrompt(
        mode: AlertProcessingMode,
        completedOnboarding: Bool,
        isPrimaryCurrencyConfirmed: Bool,
        pendingCount: Int
    ) -> Bool {
        mode == .dailyPrompt
            && completedOnboarding
            && isPrimaryCurrencyConfirmed
            && pendingCount > 0
    }

    nonisolated static func dailyPromptPayload(pendingCount: Int) -> DailySyncNotificationPayload {
        let noun = pendingCount == 1 ? "alert" : "alerts"
        return DailySyncNotificationPayload(
            title: "Daily transaction sync",
            body: "\(pendingCount) \(noun) waiting to sync locally.",
            categoryIdentifier: categoryIdentifier
        )
    }

    nonisolated static func instantOutcomePayload(
        for disposition: IngestionDisposition
    ) -> DailySyncNotificationPayload? {
        switch disposition {
        case .imported:
            DailySyncNotificationPayload(
                title: "Transaction saved",
                body: "1 alert saved locally.",
                categoryIdentifier: nil
            )
        case .needsReview:
            DailySyncNotificationPayload(
                title: "Alert needs review",
                body: "1 alert saved for review locally.",
                categoryIdentifier: nil
            )
        case .duplicate:
            DailySyncNotificationPayload(
                title: "Possible duplicate saved",
                body: "1 similar alert saved for duplicate review.",
                categoryIdentifier: nil
            )
        case .rejected, .queued, .alreadyProcessing, .processingIncomplete, .ignoredEmpty, .ignoredSelf:
            nil
        }
    }

    nonisolated static func batchSummaryPayload(
        for summary: PendingProcessingSummary
    ) -> DailySyncNotificationPayload {
        DailySyncNotificationPayload(
            title: summary.notificationTitle,
            body: summary.notificationBody,
            categoryIdentifier: summary.remaining > 0 ? categoryIdentifier : nil
        )
    }

    nonisolated static func syncUnavailablePayload() -> DailySyncNotificationPayload {
        DailySyncNotificationPayload(
            title: "Couldn't sync alerts right now",
            body: "Open Pocket Financer to finish syncing.",
            categoryIdentifier: nil
        )
    }

    static func registerCategories(
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) {
        let syncNowAction = UNNotificationAction(
            identifier: syncNowActionIdentifier,
            title: "Sync Now",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [syncNowAction],
            intentIdentifiers: [],
            options: []
        )
        client.setNotificationCategories([category])
    }

    static func authorizationStatus(
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async -> UNAuthorizationStatus {
        await client.authorizationStatus()
    }

    @discardableResult
    static func requestAuthorizationIfNeeded(
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async -> Bool {
        let status = await client.authorizationStatus()
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await client.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    static func refreshDailySchedule(
        pendingCount: Int,
        now: Date = .now,
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async {
        let snapshot = AlertProcessingSettings.snapshot(in: defaults)
        let completedOnboarding = defaults.bool(forKey: AppPreferenceKey.completedOnboarding)
        let isCurrencyConfirmed = PrimaryCurrencySettings.snapshot(in: defaults).isConfirmed

        guard
            shouldScheduleDailyPrompt(
                mode: snapshot.mode,
                completedOnboarding: completedOnboarding,
                isPrimaryCurrencyConfirmed: isCurrencyConfirmed,
                pendingCount: pendingCount
            )
        else {
            client.removePendingNotificationRequests(withIdentifiers: [dailyPromptRequestID])
            client.removeDeliveredNotifications(withIdentifiers: [dailyPromptRequestID])
            return
        }

        let components = DateComponents(
            hour: snapshot.dailyHour,
            minute: snapshot.dailyMinute
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let payload = dailyPromptPayload(pendingCount: pendingCount)
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        if let category = payload.categoryIdentifier {
            content.categoryIdentifier = category
        }

        client.removePendingNotificationRequests(withIdentifiers: [dailyPromptRequestID])
        let request = UNNotificationRequest(
            identifier: dailyPromptRequestID,
            content: content,
            trigger: trigger
        )
        try? await client.add(request)
    }

    static func postInstantOutcomeNotification(
        for disposition: IngestionDisposition,
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async {
        guard let payload = instantOutcomePayload(for: disposition) else { return }
        let status = await client.authorizationStatus()
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            return
        }
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "\(instantOutcomeNotificationIDPrefix)\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        try? await client.add(request)
    }

    static func postBatchSummaryNotification(
        _ summary: PendingProcessingSummary,
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async {
        client.removeDeliveredNotifications(withIdentifiers: [
            dailyPromptRequestID,
            syncSummaryNotificationID,
        ])
        let status = await client.authorizationStatus()
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            return
        }
        let payload = batchSummaryPayload(for: summary)
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        if let category = payload.categoryIdentifier {
            content.categoryIdentifier = category
        }
        let request = UNNotificationRequest(
            identifier: syncSummaryNotificationID,
            content: content,
            trigger: nil
        )
        try? await client.add(request)
    }

    static func postSyncUnavailableNotification(
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async {
        let status = await client.authorizationStatus()
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            return
        }
        let payload = syncUnavailablePayload()
        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.sound = .default
        if let category = payload.categoryIdentifier {
            content.categoryIdentifier = category
        }
        let request = UNNotificationRequest(
            identifier: syncUnavailableNotificationID,
            content: content,
            trigger: nil
        )
        try? await client.add(request)
    }

    static func clearAllSyncNotifications(
        client: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) {
        client.removeAllPendingNotificationRequests()
        client.removeAllDeliveredNotifications()
    }
}
