import ActivityKit
import Foundation
import SwiftData
import UIKit
import UserNotifications
import XCTest

@testable import PocketFinancer

@MainActor
private final class MockSyncLiveActivityClient: SyncLiveActivityClient {
    enum RecordedEvent: Equatable {
        case start(
            id: String,
            startedAt: Date,
            state: SyncProgressActivityAttributes.ContentState,
            staleDate: Date?
        )
        case update(
            id: String,
            state: SyncProgressActivityAttributes.ContentState,
            staleDate: Date?
        )
        case end(
            id: String,
            state: SyncProgressActivityAttributes.ContentState?,
            dismissal: SyncLiveActivityDismissal
        )
    }

    struct StartError: Error {}

    var areActivitiesEnabled = true
    var shouldThrowOnStart = false
    var nextActivityIDPrefix = "mock-activity"
    private var startCounter = 0
    var activeDescriptors: [SyncLiveActivityDescriptor] = []
    var events: [RecordedEvent] = []

    func existingActivities() -> [SyncLiveActivityDescriptor] {
        activeDescriptors
    }

    func startActivity(
        attributes: SyncProgressActivityAttributes,
        state: SyncProgressActivityAttributes.ContentState,
        staleDate: Date?
    ) throws -> String {
        if shouldThrowOnStart {
            throw StartError()
        }
        startCounter += 1
        let id = "\(nextActivityIDPrefix)-\(startCounter)"
        activeDescriptors.append(SyncLiveActivityDescriptor(id: id, phase: state.phase))
        events.append(
            .start(id: id, startedAt: attributes.startedAt, state: state, staleDate: staleDate)
        )
        return id
    }

    func updateActivity(
        id: String,
        state: SyncProgressActivityAttributes.ContentState,
        staleDate: Date?
    ) async {
        if let index = activeDescriptors.firstIndex(where: { $0.id == id }) {
            activeDescriptors[index] = SyncLiveActivityDescriptor(id: id, phase: state.phase)
        }
        events.append(.update(id: id, state: state, staleDate: staleDate))
    }

    func endActivity(
        id: String,
        state: SyncProgressActivityAttributes.ContentState?,
        dismissal: SyncLiveActivityDismissal
    ) async {
        activeDescriptors.removeAll { $0.id == id }
        events.append(.end(id: id, state: state, dismissal: dismissal))
    }
}

@MainActor
private final class MockSyncBackgroundTaskManager: SyncBackgroundTaskManaging {
    private var nextTaskID = 100
    private var expirationHandlers: [UIBackgroundTaskIdentifier: @Sendable () -> Void] = [:]
    private(set) var begunTaskNames: [String] = []
    private(set) var endedTaskIDs: [UIBackgroundTaskIdentifier] = []

    var activeTaskIDs: [UIBackgroundTaskIdentifier] {
        Array(expirationHandlers.keys)
    }

    func beginBackgroundTask(
        named name: String,
        expirationHandler: @escaping @Sendable () -> Void
    ) -> UIBackgroundTaskIdentifier {
        nextTaskID += 1
        let identifier = UIBackgroundTaskIdentifier(rawValue: nextTaskID)
        begunTaskNames.append(name)
        expirationHandlers[identifier] = expirationHandler
        return identifier
    }

    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        endedTaskIDs.append(identifier)
        expirationHandlers.removeValue(forKey: identifier)
    }

    func triggerExpiration(for identifier: UIBackgroundTaskIdentifier? = nil) {
        let targetID = identifier ?? expirationHandlers.keys.sorted { $0.rawValue < $1.rawValue }.last
        guard let targetID, let handler = expirationHandlers[targetID] else { return }
        handler()
    }
}

@MainActor
private final class MockNotificationClient: DailySyncNotificationCenterClient {
    var authStatus: UNAuthorizationStatus = .authorized
    var addedRequests: [UNNotificationRequest] = []
    var removedPendingIdentifiers: [[String]] = []

    func setNotificationCategories(_ categories: Set<UNNotificationCategory>) {}

    func authorizationStatus() async -> UNAuthorizationStatus { authStatus }

    func requestAuthorization(options _: UNAuthorizationOptions) async throws -> Bool { true }

    func add(_ request: UNNotificationRequest) async throws {
        addedRequests.append(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removedPendingIdentifiers.append(identifiers)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {}

    func removeAllPendingNotificationRequests() {}

    func removeAllDeliveredNotifications() {}
}

@MainActor
private final class ExtractorGate {
    var callSequence = 0
    var onFirstCallStarted: CheckedContinuation<Void, Never>?
    var resumeFirstCall: CheckedContinuation<Void, Never>?

    func waitForFirstCall() async {
        await withCheckedContinuation { continuation in
            onFirstCallStarted = continuation
        }
    }

    func unblockFirstCall() {
        resumeFirstCall?.resume()
        resumeFirstCall = nil
    }
}

private nonisolated struct ControllableSmsExtractor: FoundationSmsExtracting {
    private let responseProvider: @MainActor @Sendable (String) async throws -> DirectSelectorResponse

    init(responseProvider: @escaping @MainActor @Sendable (String) async throws -> DirectSelectorResponse) {
        self.responseProvider = responseProvider
    }

    func extract(requestJSON: String) async throws -> DirectSelectorResponse {
        try await responseProvider(requestJSON)
    }
}

final class SyncLiveActivityTests: XCTestCase {
    @MainActor
    func testManagerNoOpsGracefullyWhenLiveActivitiesDisabled() async {
        let client = MockSyncLiveActivityClient()
        client.areActivitiesEnabled = false
        let manager = SyncLiveActivityManager(client: client)

        await manager.startOrResumeSync(totalCount: 5)
        XCTAssertFalse(manager.isActivityActive)
        XCTAssertNil(manager.activeActivityID)

        await manager.updateProgress(
            processedCount: 2,
            totalCount: 5,
            importedCount: 1,
            needsReviewCount: 1,
            remainingCount: 3
        )
        await manager.pauseSync(
            processedCount: 2,
            totalCount: 5,
            importedCount: 1,
            needsReviewCount: 1,
            remainingCount: 3
        )
        await manager.completeSync(
            processedCount: 5,
            totalCount: 5,
            importedCount: 4,
            needsReviewCount: 1,
            remainingCount: 0
        )
        await manager.cancelSync()

        XCTAssertTrue(client.events.isEmpty)
        XCTAssertFalse(manager.isActivityActive)
    }

    @MainActor
    func testManagerNoOpsGracefullyWhenStartThrows() async {
        let client = MockSyncLiveActivityClient()
        client.shouldThrowOnStart = true
        let manager = SyncLiveActivityManager(client: client)

        await manager.startOrResumeSync(totalCount: 3)
        XCTAssertFalse(manager.isActivityActive)
        XCTAssertNil(manager.activeActivityID)

        await manager.updateProgress(
            processedCount: 1,
            totalCount: 3,
            importedCount: 1,
            needsReviewCount: 0,
            remainingCount: 2
        )
        await manager.completeSync(
            processedCount: 3,
            totalCount: 3,
            importedCount: 3,
            needsReviewCount: 0,
            remainingCount: 0
        )

        XCTAssertTrue(client.events.isEmpty)
    }

    @MainActor
    func testManagerThrottlesProgressDeduplicatesAndCompletesWithAfterDismissal() async {
        let client = MockSyncLiveActivityClient()
        var currentTime = Date(timeIntervalSince1970: 1_000)
        let manager = SyncLiveActivityManager(
            client: client,
            minimumUpdateInterval: 0.5,
            completionDismissalDelay: 8,
            now: { currentTime }
        )

        await manager.startOrResumeSync(totalCount: 4)
        XCTAssertTrue(manager.isActivityActive)
        XCTAssertEqual(client.events.count, 1)

        // Within throttle window (0.1s < 0.5s) -> throttled.
        currentTime = currentTime.addingTimeInterval(0.1)
        await manager.updateProgress(
            processedCount: 1,
            totalCount: 4,
            importedCount: 1,
            needsReviewCount: 0,
            remainingCount: 3
        )
        XCTAssertEqual(client.events.count, 1)

        // Beyond throttle window (0.6s >= 0.5s) -> delivered.
        currentTime = currentTime.addingTimeInterval(0.6)
        await manager.updateProgress(
            processedCount: 2,
            totalCount: 4,
            importedCount: 1,
            needsReviewCount: 1,
            remainingCount: 2
        )
        XCTAssertEqual(client.events.count, 2)

        // Identical state after interval -> deduplicated.
        currentTime = currentTime.addingTimeInterval(1.0)
        await manager.updateProgress(
            processedCount: 2,
            totalCount: 4,
            importedCount: 1,
            needsReviewCount: 1,
            remainingCount: 2
        )
        XCTAssertEqual(client.events.count, 2)

        // Completion bypasses throttle and ends with .after(8).
        await manager.completeSync(
            processedCount: 4,
            totalCount: 4,
            importedCount: 3,
            needsReviewCount: 1,
            remainingCount: 0
        )
        XCTAssertFalse(manager.isActivityActive)
        XCTAssertEqual(client.events.count, 3)

        guard case .end(let endedID, let finalState, let dismissal) = client.events.last else {
            return XCTFail("Expected .end event")
        }
        XCTAssertEqual(endedID, "mock-activity-1")
        XCTAssertEqual(finalState?.phase, .completed)
        XCTAssertEqual(finalState?.processedCount, 4)
        XCTAssertEqual(finalState?.importedCount, 3)
        XCTAssertEqual(finalState?.needsReviewCount, 1)
        XCTAssertEqual(finalState?.remainingCount, 0)
        XCTAssertEqual(dismissal, .after(8))
    }

    @MainActor
    func testManagerReconcilesStaleActivitiesOnLaunchAndReusesPausedActivityOnResume() async {
        let client = MockSyncLiveActivityClient()
        client.activeDescriptors = [
            SyncLiveActivityDescriptor(id: "stale-syncing", phase: .syncing),
            SyncLiveActivityDescriptor(id: "stale-paused", phase: .paused),
        ]
        let manager = SyncLiveActivityManager(client: client, minimumUpdateInterval: 0)

        await manager.reconcileStaleActivities()
        XCTAssertTrue(client.activeDescriptors.isEmpty)
        XCTAssertEqual(
            client.events,
            [
                .end(id: "stale-syncing", state: nil, dismissal: .immediate),
                .end(id: "stale-paused", state: nil, dismissal: .immediate),
            ]
        )

        client.events.removeAll()
        await manager.startOrResumeSync(totalCount: 5)
        await manager.pauseSync(
            processedCount: 2,
            totalCount: 5,
            importedCount: 2,
            needsReviewCount: 0,
            remainingCount: 3
        )
        XCTAssertEqual(manager.lastPublishedState?.phase, .paused)
        XCTAssertEqual(manager.lastPublishedState?.statusSubtitle, "Paused — open app to resume")

        // Resuming while the paused activity still exists updates it in place instead of starting a duplicate.
        await manager.startOrResumeSync(totalCount: 3)
        XCTAssertEqual(manager.activeActivityID, "mock-activity-1")
        XCTAssertEqual(manager.lastPublishedState?.phase, .syncing)
        XCTAssertEqual(client.activeDescriptors.count, 1)

        await manager.cancelSync()
        XCTAssertFalse(manager.isActivityActive)
        guard case .end(let cancelledID, let cancelState, let dismissal) = client.events.last else {
            return XCTFail("Expected immediate end on cancel")
        }
        XCTAssertEqual(cancelledID, "mock-activity-1")
        XCTAssertNil(cancelState)
        XCTAssertEqual(dismissal, .immediate)
    }

    @MainActor
    func testCoordinatorForegroundSyncLifecycleCompletesAndUpdatesLiveActivity() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let suiteName = "PocketFinancerTests.SyncLiveActivity.Complete.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        PrimaryCurrencySettings.confirm("INR", in: defaults)

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let seeder = AlertIngestionService(context: context)
        _ = try seeder.enqueue(
            body: "Your OTP for login is 112233. Do not share.",
            sender: "SYNTH-OTP",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            origin: .shortcut
        )
        _ = try seeder.enqueue(
            body: TestFixtures.validBody,
            sender: "SYNTH-BANK",
            receivedAt: TestFixtures.receivedAt.addingTimeInterval(60),
            sourceApplication: "Messages",
            origin: .shortcut
        )

        let liveActivityClient = MockSyncLiveActivityClient()
        let manager = SyncLiveActivityManager(client: liveActivityClient, minimumUpdateInterval: 0)
        let backgroundTasks = MockSyncBackgroundTaskManager()
        let notificationClient = MockNotificationClient()
        let coordinator = AlertSyncCoordinator(
            liveActivityManager: manager,
            backgroundTaskManager: backgroundTasks
        )

        let rawOutput = try TestFixtures.strictPostedOutput(for: TestFixtures.validBody)
        coordinator.startForegroundSync(
            context: context,
            liveEngine: nil,
            defaults: defaults,
            notificationClient: notificationClient,
            smsExtractor: FixedSmsExtractor(rawOutput: rawOutput),
            extractorEligibilityOverride: true
        )

        await coordinator.waitForForegroundSync()

        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertFalse(coordinator.isPausedForBackgroundExpiration)
        XCTAssertFalse(manager.isActivityActive)
        XCTAssertEqual(AlertIngestionService.pendingAlertCount(in: context), 0)
        XCTAssertEqual(backgroundTasks.begunTaskNames, ["pocketfinancer.foreground-sync"])
        XCTAssertEqual(backgroundTasks.endedTaskIDs.count, 1)
        XCTAssertTrue(backgroundTasks.activeTaskIDs.isEmpty)

        guard case .start(_, _, let initialState, _) = liveActivityClient.events.first else {
            return XCTFail("Expected Live Activity start")
        }
        XCTAssertEqual(initialState.phase, .syncing)
        XCTAssertEqual(initialState.totalCount, 2)
        XCTAssertEqual(initialState.remainingCount, 2)

        guard case .end(_, let finalState, let dismissal) = liveActivityClient.events.last else {
            return XCTFail("Expected Live Activity end")
        }
        XCTAssertEqual(finalState?.phase, .completed)
        XCTAssertEqual(finalState?.processedCount, 2)
        XCTAssertEqual(finalState?.importedCount, 1)
        XCTAssertEqual(finalState?.needsReviewCount, 0)
        XCTAssertEqual(finalState?.remainingCount, 0)
        XCTAssertEqual(dismissal, .after(SyncLiveActivityManager.defaultCompletionDismissalDelay))

        // Ensure no sensitive alert text or sender leaked into any recorded Live Activity state.
        let serializedDescriptions = liveActivityClient.events.map { "\($0)" }.joined(separator: "\n")
        XCTAssertFalse(serializedDescriptions.contains("SYNTH-BANK"))
        XCTAssertFalse(serializedDescriptions.contains("Demo Store"))
        XCTAssertFalse(serializedDescriptions.contains("XXXXXX0000"))
    }

    @MainActor
    func testCoordinatorBackgroundExpirationPausesLiveActivityAndResumesOnForegroundReturn() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let suiteName = "PocketFinancerTests.SyncLiveActivity.PauseResume.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        PrimaryCurrencySettings.confirm("INR", in: defaults)

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let seeder = AlertIngestionService(context: context)
        let bodies = [
            TestFixtures.validBody,
            "ICICI Bank: Rs.250.00 debited from card XX4321 on 06-08-2026 at Coffee House.",
            "SBI Bank: Rs.150.00 debited from a/c XX9999 on 07-08-2026 at Book Store.",
        ]
        for (offset, body) in bodies.enumerated() {
            _ = try seeder.enqueue(
                body: body,
                sender: "SYNTH-BANK-\(offset)",
                receivedAt: TestFixtures.receivedAt.addingTimeInterval(TimeInterval(offset * 60)),
                sourceApplication: "Messages",
                origin: .shortcut
            )
        }

        let liveActivityClient = MockSyncLiveActivityClient()
        let manager = SyncLiveActivityManager(client: liveActivityClient, minimumUpdateInterval: 0)
        let backgroundTasks = MockSyncBackgroundTaskManager()
        let notificationClient = MockNotificationClient()
        let coordinator = AlertSyncCoordinator(
            liveActivityManager: manager,
            backgroundTaskManager: backgroundTasks
        )

        let rawFirst = try TestFixtures.strictPostedOutput(for: bodies[0])
        let rawSecond = try TestFixtures.strictPostedOutput(
            for: bodies[1],
            amountText: "Rs.250.00",
            amountValue: "250.00",
            directionText: "debited",
            accountReference: "XX4321",
            accountText: "XX4321",
            counterpartyText: "Coffee House"
        )
        let rawThird = try TestFixtures.strictPostedOutput(
            for: bodies[2],
            amountText: "Rs.150.00",
            amountValue: "150.00",
            directionText: "debited",
            accountReference: "XX9999",
            accountText: "XX9999",
            counterpartyText: "Book Store"
        )
        let outputs = [rawFirst, rawSecond, rawThird]

        let gate = ExtractorGate()
        let sequencedExtractor = ControllableSmsExtractor { requestJSON in
            let currentCall = gate.callSequence
            gate.callSequence += 1
            if currentCall == 0 {
                gate.onFirstCallStarted?.resume()
                gate.onFirstCallStarted = nil
                await withCheckedContinuation { continuation in
                    gate.resumeFirstCall = continuation
                }
            }
            return DirectSelectorResponse(
                rawOutput: outputs[currentCall],
                runtimeProfileJSON: SmsFlatExtractionProjector.runtimeProfileJSON,
                requestJSON: requestJSON,
                completion: "complete"
            )
        }

        let waitForFirstStart = Task { @MainActor in
            await gate.waitForFirstCall()
        }

        coordinator.startForegroundSync(
            context: context,
            liveEngine: nil,
            defaults: defaults,
            notificationClient: notificationClient,
            smsExtractor: sequencedExtractor,
            extractorEligibilityOverride: true
        )

        await waitForFirstStart.value
        XCTAssertEqual(backgroundTasks.activeTaskIDs.count, 1)

        // User leaves app and background execution time expires mid-sync.
        coordinator.handleSceneDidLeaveActive()
        backgroundTasks.triggerExpiration()
        await Task.yield()

        // Unblock the in-flight first alert; remaining 2 alerts must NOT run until return.
        gate.unblockFirstCall()
        await coordinator.waitForForegroundSync()

        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertTrue(coordinator.isPausedForBackgroundExpiration)
        XCTAssertEqual(AlertIngestionService.pendingAlertCount(in: context), 2)
        XCTAssertTrue(backgroundTasks.activeTaskIDs.isEmpty)
        XCTAssertTrue(manager.isActivityActive)
        XCTAssertEqual(manager.lastPublishedState?.phase, .paused)
        XCTAssertEqual(manager.lastPublishedState?.statusSubtitle, "Paused — open app to resume")
        XCTAssertEqual(manager.lastPublishedState?.remainingCount, 2)

        // User returns to the app -> paused sync resumes and finishes remaining 2 alerts.
        coordinator.handleSceneDidBecomeActive(
            context: context,
            liveEngine: nil,
            completedOnboarding: true,
            confirmedPrimaryCurrency: "INR",
            defaults: defaults,
            notificationClient: notificationClient,
            smsExtractor: sequencedExtractor,
            extractorEligibilityOverride: true
        )
        await coordinator.waitForForegroundSync()

        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertFalse(coordinator.isPausedForBackgroundExpiration)
        XCTAssertEqual(AlertIngestionService.pendingAlertCount(in: context), 0)
        XCTAssertFalse(manager.isActivityActive)
        guard case .end(_, let completedState, let dismissal) = liveActivityClient.events.last else {
            return XCTFail("Expected completion end event after resume")
        }
        XCTAssertEqual(completedState?.phase, .completed)
        XCTAssertEqual(completedState?.processedCount, 2)
        XCTAssertEqual(completedState?.remainingCount, 0)
        XCTAssertEqual(dismissal, .after(SyncLiveActivityManager.defaultCompletionDismissalDelay))
    }

    @MainActor
    func testReturningToAppWithZeroRemainingAlertsEndsPausedLiveActivityCleanly() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let suiteName = "PocketFinancerTests.SyncLiveActivity.PausedEmpty.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        PrimaryCurrencySettings.confirm("INR", in: defaults)

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let seeder = AlertIngestionService(context: context)
        _ = try seeder.enqueue(
            body: TestFixtures.validBody,
            sender: "SYNTH-BANK",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            origin: .shortcut
        )
        _ = try seeder.enqueue(
            body: "ICICI Bank: Rs.250.00 debited from card XX4321 on 06-08-2026 at Coffee House.",
            sender: "SYNTH-ICICI",
            receivedAt: TestFixtures.receivedAt.addingTimeInterval(60),
            sourceApplication: "Messages",
            origin: .shortcut
        )

        let liveActivityClient = MockSyncLiveActivityClient()
        let manager = SyncLiveActivityManager(client: liveActivityClient, minimumUpdateInterval: 0)
        let backgroundTasks = MockSyncBackgroundTaskManager()
        let notificationClient = MockNotificationClient()
        let coordinator = AlertSyncCoordinator(
            liveActivityManager: manager,
            backgroundTaskManager: backgroundTasks
        )

        let gate = ExtractorGate()
        let rawOutput = try TestFixtures.strictPostedOutput(for: TestFixtures.validBody)
        let extractor = ControllableSmsExtractor { requestJSON in
            gate.onFirstCallStarted?.resume()
            gate.onFirstCallStarted = nil
            await withCheckedContinuation { continuation in
                gate.resumeFirstCall = continuation
            }
            return DirectSelectorResponse(
                rawOutput: rawOutput,
                runtimeProfileJSON: SmsFlatExtractionProjector.runtimeProfileJSON,
                requestJSON: requestJSON,
                completion: "complete"
            )
        }

        let waitStarted = Task { @MainActor in
            await gate.waitForFirstCall()
        }
        coordinator.startForegroundSync(
            context: context,
            liveEngine: nil,
            defaults: defaults,
            notificationClient: notificationClient,
            smsExtractor: extractor,
            extractorEligibilityOverride: true
        )
        await waitStarted.value

        coordinator.handleSceneDidLeaveActive()
        backgroundTasks.triggerExpiration()
        await Task.yield()
        gate.unblockFirstCall()
        await coordinator.waitForForegroundSync()

        XCTAssertTrue(coordinator.isPausedForBackgroundExpiration)
        XCTAssertEqual(manager.lastPublishedState?.phase, .paused)

        // Simulate the remaining alert having been processed or cleared before user returns.
        try LocalDataService(context: context).eraseAll()
        XCTAssertEqual(AlertIngestionService.pendingAlertCount(in: context), 0)

        coordinator.handleSceneDidBecomeActive(
            context: context,
            liveEngine: nil,
            completedOnboarding: true,
            confirmedPrimaryCurrency: "INR",
            defaults: defaults,
            notificationClient: notificationClient
        )
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertFalse(coordinator.isPausedForBackgroundExpiration)
        XCTAssertFalse(manager.isActivityActive)
        guard case .end(_, let endState, let dismissal) = liveActivityClient.events.last else {
            return XCTFail("Expected paused Live Activity to end immediately when 0 alerts remain")
        }
        XCTAssertNil(endState)
        XCTAssertEqual(dismissal, .immediate)
    }

    @MainActor
    func testExplicitCancellationEndsLiveActivityImmediately() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let suiteName = "PocketFinancerTests.SyncLiveActivity.Cancel.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        PrimaryCurrencySettings.confirm("INR", in: defaults)

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let seeder = AlertIngestionService(context: context)
        _ = try seeder.enqueue(
            body: TestFixtures.validBody,
            sender: "SYNTH-BANK",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            origin: .shortcut
        )

        let liveActivityClient = MockSyncLiveActivityClient()
        let manager = SyncLiveActivityManager(client: liveActivityClient, minimumUpdateInterval: 0)
        let backgroundTasks = MockSyncBackgroundTaskManager()
        let notificationClient = MockNotificationClient()
        let liveEngine = LiveEngineCoordinator()
        let coordinator = AlertSyncCoordinator(
            liveActivityManager: manager,
            backgroundTaskManager: backgroundTasks
        )

        let gate = ExtractorGate()
        let rawOutput = try TestFixtures.strictPostedOutput(for: TestFixtures.validBody)
        let extractor = ControllableSmsExtractor { requestJSON in
            gate.onFirstCallStarted?.resume()
            gate.onFirstCallStarted = nil
            await withCheckedContinuation { continuation in
                gate.resumeFirstCall = continuation
            }
            return DirectSelectorResponse(
                rawOutput: rawOutput,
                runtimeProfileJSON: SmsFlatExtractionProjector.runtimeProfileJSON,
                requestJSON: requestJSON,
                completion: "complete"
            )
        }

        let waitStarted = Task { @MainActor in
            await gate.waitForFirstCall()
        }
        coordinator.startForegroundSync(
            context: context,
            liveEngine: liveEngine,
            defaults: defaults,
            notificationClient: notificationClient,
            smsExtractor: extractor,
            extractorEligibilityOverride: true
        )
        await waitStarted.value

        coordinator.cancelForegroundSync(liveEngine: liveEngine)
        gate.unblockFirstCall()
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertFalse(coordinator.isSyncing)
        XCTAssertFalse(manager.isActivityActive)
        XCTAssertTrue(backgroundTasks.activeTaskIDs.isEmpty)
        guard case .end(_, let cancelState, let dismissal) = liveActivityClient.events.last else {
            return XCTFail("Expected immediate end on explicit cancellation")
        }
        XCTAssertNil(cancelState)
        XCTAssertEqual(dismissal, .immediate)
    }
}
