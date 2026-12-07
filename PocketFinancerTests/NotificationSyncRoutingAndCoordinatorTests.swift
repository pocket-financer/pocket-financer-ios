import Foundation
import SwiftData
import UIKit
import UserNotifications
import XCTest

@testable import PocketFinancer

@MainActor
private final class MockRoutingNotificationCenterClient: DailySyncNotificationCenterClient {
    var authStatus: UNAuthorizationStatus = .authorized
    var requestAuthorizationResult = true
    var registeredCategories: Set<UNNotificationCategory> = []
    var addedRequests: [UNNotificationRequest] = []
    var removedPendingIdentifiers: [[String]] = []
    var removedDeliveredIdentifiers: [[String]] = []

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {
        registeredCategories = categories
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        authStatus
    }

    func requestAuthorization(options _: UNAuthorizationOptions) async throws -> Bool {
        requestAuthorizationResult
    }

    func add(_ request: UNNotificationRequest) async throws {
        addedRequests.append(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removedPendingIdentifiers.append(identifiers)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedDeliveredIdentifiers.append(identifiers)
    }

    func removeAllPendingNotificationRequests() {}

    func removeAllDeliveredNotifications() {}
}

@MainActor
private final class MockCoordinatorBackgroundTaskManager: SyncBackgroundTaskManaging {
    private var nextID = 1
    private(set) var begunNames: [String] = []
    private(set) var endedIDs: [UIBackgroundTaskIdentifier] = []

    func beginBackgroundTask(
        named name: String,
        expirationHandler _: @escaping @Sendable () -> Void
    ) -> UIBackgroundTaskIdentifier {
        let id = UIBackgroundTaskIdentifier(rawValue: nextID)
        nextID += 1
        begunNames.append(name)
        return id
    }

    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        endedIDs.append(identifier)
    }
}

final class NotificationSyncRoutingAndCoordinatorTests: XCTestCase {
    @MainActor
    func testNotificationBodyTapRequestsForegroundSyncOnlyForDailyPromptCategory() async {
        let delegate = PocketFinancerAppDelegate()
        let coordinator = AlertSyncCoordinator(
            backgroundTaskManager: MockCoordinatorBackgroundTaskManager()
        )

        // Instant outcome / completed batch summary (empty category) should NOT request foreground sync.
        await delegate.handleNotificationResponse(
            actionIdentifier: UNNotificationDefaultActionIdentifier,
            categoryIdentifier: "",
            coordinator: coordinator
        )
        XCTAssertFalse(coordinator.pendingNotificationLaunchSync)

        // Daily prompt or paused batch summary (remaining > 0) carries DAILY_SYNC_PROMPT category -> requests sync.
        await delegate.handleNotificationResponse(
            actionIdentifier: UNNotificationDefaultActionIdentifier,
            categoryIdentifier: DailySyncNotificationManager.categoryIdentifier,
            coordinator: coordinator
        )
        XCTAssertTrue(coordinator.pendingNotificationLaunchSync)
        XCTAssertTrue(coordinator.consumeNotificationLaunchSync())
        XCTAssertFalse(coordinator.pendingNotificationLaunchSync)

        // Sync Now action invokes background sync without setting pendingNotificationLaunchSync.
        var backgroundSyncTriggered = false
        await delegate.handleNotificationResponse(
            actionIdentifier: DailySyncNotificationManager.syncNowActionIdentifier,
            categoryIdentifier: DailySyncNotificationManager.categoryIdentifier,
            coordinator: coordinator,
            runBackgroundSync: {
                backgroundSyncTriggered = true
                return nil
            }
        )
        XCTAssertTrue(backgroundSyncTriggered)
        XCTAssertFalse(coordinator.pendingNotificationLaunchSync)
    }

    @MainActor
    func testBackgroundNotificationSyncPostsUnavailableNotificationWhenDatabaseOpenThrows() async throws {
        struct MockDatabaseOpenError: Error {}

        let suiteName = "PocketFinancerTests.BgSyncDBError.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: AppPreferenceKey.completedOnboarding)
        PrimaryCurrencySettings.confirm("INR", in: defaults)

        let client = MockRoutingNotificationCenterClient()
        let bgTaskManager = MockCoordinatorBackgroundTaskManager()
        let coordinator = AlertSyncCoordinator(backgroundTaskManager: bgTaskManager)

        let summary = await coordinator.runBackgroundNotificationSync(
            openDatabase: { throw MockDatabaseOpenError() },
            defaults: defaults,
            notificationClient: client
        )

        XCTAssertNil(summary)
        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertEqual(bgTaskManager.begunNames.count, 1)
        XCTAssertEqual(bgTaskManager.endedIDs.count, 1)
        XCTAssertEqual(client.addedRequests.count, 1)
        let request = try XCTUnwrap(client.addedRequests.first)
        XCTAssertEqual(request.identifier, DailySyncNotificationManager.syncUnavailableNotificationID)
        XCTAssertEqual(request.content.title, DailySyncNotificationManager.syncUnavailablePayload().title)
        XCTAssertEqual(request.content.body, DailySyncNotificationManager.syncUnavailablePayload().body)
        XCTAssertEqual(request.content.categoryIdentifier, "")
    }

    @MainActor
    func testBackgroundNotificationSyncPostsUnavailableNotificationWhenOnboardingOrCurrencyIncomplete() async throws {
        let suiteName = "PocketFinancerTests.BgSyncGuard.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Onboarding incomplete
        defaults.set(false, forKey: AppPreferenceKey.completedOnboarding)
        PrimaryCurrencySettings.confirm("INR", in: defaults)

        let client1 = MockRoutingNotificationCenterClient()
        let coordinator = AlertSyncCoordinator(
            backgroundTaskManager: MockCoordinatorBackgroundTaskManager()
        )
        var openCalled = false
        let summary1 = await coordinator.runBackgroundNotificationSync(
            openDatabase: {
                openCalled = true
                return try TestFixtures.makeInMemoryDatabase()
            },
            defaults: defaults,
            notificationClient: client1
        )
        XCTAssertNil(summary1)
        XCTAssertFalse(openCalled)
        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertEqual(client1.addedRequests.count, 1)
        XCTAssertEqual(
            client1.addedRequests.first?.identifier,
            DailySyncNotificationManager.syncUnavailableNotificationID
        )

        // Currency unconfirmed
        defaults.set(true, forKey: AppPreferenceKey.completedOnboarding)
        PrimaryCurrencySettings.reset(in: defaults)

        let client2 = MockRoutingNotificationCenterClient()
        let summary2 = await coordinator.runBackgroundNotificationSync(
            openDatabase: {
                openCalled = true
                return try TestFixtures.makeInMemoryDatabase()
            },
            defaults: defaults,
            notificationClient: client2
        )
        XCTAssertNil(summary2)
        XCTAssertFalse(openCalled)
        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertEqual(client2.addedRequests.count, 1)
        XCTAssertEqual(
            client2.addedRequests.first?.identifier,
            DailySyncNotificationManager.syncUnavailableNotificationID
        )
    }

    @MainActor
    func testPostSyncUnavailableNotificationRespectsDeniedAuthorization() async {
        let client = MockRoutingNotificationCenterClient()
        client.authStatus = .denied

        await DailySyncNotificationManager.postSyncUnavailableNotification(client: client)
        XCTAssertTrue(client.addedRequests.isEmpty)
    }

    @MainActor
    func testBackgroundNotificationSyncSetsIsSyncingAndRejectsOverlappingSyncs() async throws {
        let suiteName = "PocketFinancerTests.BgSyncOverlap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: AppPreferenceKey.completedOnboarding)
        PrimaryCurrencySettings.confirm("INR", in: defaults)
        AlertProcessingSettings.setMode(.dailyPrompt, in: defaults)

        let database = try TestFixtures.makeInMemoryDatabase()
        let client = MockRoutingNotificationCenterClient()
        let bgTaskManager = MockCoordinatorBackgroundTaskManager()
        let coordinator = AlertSyncCoordinator(backgroundTaskManager: bgTaskManager)

        var openContinuation: CheckedContinuation<AppDatabase, any Error>?
        var didEnterFirstOpen = false

        let firstTask = Task { @MainActor in
            await coordinator.runBackgroundNotificationSync(
                softBudgetSeconds: 10,
                openDatabase: {
                    didEnterFirstOpen = true
                    return try await withCheckedThrowingContinuation { continuation in
                        openContinuation = continuation
                    }
                },
                defaults: defaults,
                notificationClient: client
            )
        }

        // Let the first task reach openDatabase().
        while !didEnterFirstOpen {
            await Task.yield()
        }

        XCTAssertTrue(coordinator.isSyncing)

        // Overlapping background notification sync must return nil immediately without opening DB or posting notifications.
        var secondOpenCalled = false
        let overlappingClient = MockRoutingNotificationCenterClient()
        let overlappingResult = await coordinator.runBackgroundNotificationSync(
            openDatabase: {
                secondOpenCalled = true
                return database
            },
            defaults: defaults,
            notificationClient: overlappingClient
        )
        XCTAssertNil(overlappingResult)
        XCTAssertFalse(secondOpenCalled)
        XCTAssertTrue(overlappingClient.addedRequests.isEmpty)
        XCTAssertTrue(coordinator.isSyncing)

        // Overlapping foreground sync must also be ignored while background notification sync holds isSyncing.
        coordinator.startForegroundSync(
            context: database.container.mainContext,
            liveEngine: nil,
            defaults: defaults,
            notificationClient: overlappingClient
        )
        XCTAssertNil(coordinator.lastSyncNotice)
        XCTAssertTrue(coordinator.isSyncing)

        // Release the first background sync and verify isSyncing resets to false.
        openContinuation?.resume(returning: database)
        let firstResult = await firstTask.value
        XCTAssertNotNil(firstResult)
        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertEqual(bgTaskManager.begunNames.count, 1)
        XCTAssertEqual(bgTaskManager.endedIDs.count, 1)
    }
}
