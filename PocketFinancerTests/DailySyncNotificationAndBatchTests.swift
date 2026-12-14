import Foundation
import SwiftData
import UserNotifications
import XCTest

@testable import PocketFinancer

@MainActor
private final class MockNotificationCenterClient: DailySyncNotificationCenterClient {
    var authStatus: UNAuthorizationStatus = .authorized
    var requestAuthorizationResult = true
    var registeredCategories: Set<UNNotificationCategory> = []
    var addedRequests: [UNNotificationRequest] = []
    var removedPendingIdentifiers: [[String]] = []
    var removedDeliveredIdentifiers: [[String]] = []
    var clearAllPendingCount = 0
    var clearAllDeliveredCount = 0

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

    func removeAllPendingNotificationRequests() {
        clearAllPendingCount += 1
    }

    func removeAllDeliveredNotifications() {
        clearAllDeliveredCount += 1
    }
}

final class DailySyncNotificationAndBatchTests: XCTestCase {
    func testPendingProcessingSummaryFormatsCountOnlyCopyWithoutSensitiveData() {
        let complete = PendingProcessingSummary(
            processed: 6,
            imported: 3,
            needsReview: 1,
            rejected: 2,
            duplicates: 0,
            remaining: 0,
            stoppedEarly: false
        )
        XCTAssertEqual(complete.notificationTitle, "Transaction sync complete")
        XCTAssertEqual(complete.notificationBody, "3 saved locally, 1 for review, 2 skipped.")

        let stoppedEarly = PendingProcessingSummary(
            processed: 4,
            imported: 4,
            needsReview: 0,
            rejected: 0,
            duplicates: 0,
            remaining: 6,
            stoppedEarly: true
        )
        XCTAssertEqual(stoppedEarly.notificationTitle, "Transaction sync paused")
        XCTAssertEqual(
            stoppedEarly.notificationBody,
            "4 saved locally · 6 remaining. Tap to finish in app."
        )

        let empty = PendingProcessingSummary(
            processed: 0,
            imported: 0,
            needsReview: 0,
            rejected: 0,
            duplicates: 0,
            remaining: 0,
            stoppedEarly: false
        )
        XCTAssertEqual(empty.notificationTitle, "No alerts synced")
        XCTAssertEqual(empty.notificationBody, "No pending alerts needed processing.")
    }

    @MainActor
    func testProcessPendingBatchRespectsShouldContinueAndPreservesRemainingPendingAlerts() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let service = AlertIngestionService(
            context: context,
            smsExtractor: FixedSmsExtractor(
                rawOutput: try TestFixtures.strictPostedOutput(for: TestFixtures.validBody)),
            extractorEligibilityOverride: true
        )

        let first = try service.enqueue(
            body: "Your OTP for login is 123456. Do not share with anyone.",
            sender: "SYNTH-OTP",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            origin: .shortcut
        )
        let second = try service.enqueue(
            body: TestFixtures.validBody,
            sender: "SYNTH-BANK",
            receivedAt: TestFixtures.receivedAt.addingTimeInterval(60),
            sourceApplication: "Messages",
            origin: .shortcut
        )
        let third = try service.enqueue(
            body: "ICICI Bank: Rs.250.00 debited from card XX4321 on 06-08-2026 at Coffee House.",
            sender: "SYNTH-ICICI",
            receivedAt: TestFixtures.receivedAt.addingTimeInterval(120),
            sourceApplication: "Messages",
            origin: .shortcut
        )

        XCTAssertEqual(first.disposition, .queued)
        XCTAssertEqual(second.disposition, .queued)
        XCTAssertEqual(third.disposition, .queued)
        XCTAssertEqual(AlertIngestionService.pendingAlertCount(in: context), 3)

        var checkCount = 0
        let summary = await service.processPendingBatch(
            limit: 10,
            shouldContinue: {
                checkCount += 1
                return checkCount == 1
            }
        )

        XCTAssertEqual(summary.processed, 1)
        XCTAssertEqual(summary.rejected, 1)
        XCTAssertEqual(summary.remaining, 2)
        XCTAssertTrue(summary.stoppedEarly)
        XCTAssertEqual(AlertIngestionService.pendingAlertCount(in: context), 2)

        let alerts = try context.fetch(FetchDescriptor<InboxAlert>())
        let stillPending = alerts.filter { $0.status == .pending }
        XCTAssertEqual(stillPending.count, 2)
        XCTAssertTrue(stillPending.allSatisfy { !$0.rawBody.isEmpty })
    }

    @MainActor
    func testDailyNotificationScheduleCancelsUnlessDailyModeReadyAndPendingGreaterThanZero() async throws {
        let suiteName = "PocketFinancerTests.DailySchedule.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(
            utcCalendar.date(from: DateComponents(year: 2026, month: 8, day: 15, hour: 18, minute: 0))
        )

        defaults.set(true, forKey: AppPreferenceKey.completedOnboarding)
        PrimaryCurrencySettings.confirm("INR", in: defaults)
        AlertProcessingSettings.setDailyTime(hour: 21, minute: 15, in: defaults)

        // Manual mode -> cancels, schedules nothing.
        let manualClient = MockNotificationCenterClient()
        AlertProcessingSettings.setMode(.manual, in: defaults)
        await DailySyncNotificationManager.refreshDailySchedule(
            pendingCount: 3,
            now: now,
            defaults: defaults,
            calendar: utcCalendar,
            client: manualClient
        )
        XCTAssertTrue(manualClient.addedRequests.isEmpty)
        XCTAssertEqual(manualClient.removedPendingIdentifiers.last, [DailySyncNotificationManager.dailyPromptRequestID])

        // Daily mode with 0 pending -> quiet day, cancels stale requests.
        let quietClient = MockNotificationCenterClient()
        AlertProcessingSettings.setMode(.dailyPrompt, in: defaults)
        await DailySyncNotificationManager.refreshDailySchedule(
            pendingCount: 0,
            now: now,
            defaults: defaults,
            calendar: utcCalendar,
            client: quietClient
        )
        XCTAssertTrue(quietClient.addedRequests.isEmpty)
        XCTAssertEqual(quietClient.removedPendingIdentifiers.last, [DailySyncNotificationManager.dailyPromptRequestID])

        // Daily mode with unconfirmed currency -> cancels.
        let unconfirmedClient = MockNotificationCenterClient()
        PrimaryCurrencySettings.reset(in: defaults)
        await DailySyncNotificationManager.refreshDailySchedule(
            pendingCount: 2,
            now: now,
            defaults: defaults,
            calendar: utcCalendar,
            client: unconfirmedClient
        )
        XCTAssertTrue(unconfirmedClient.addedRequests.isEmpty)

        // Daily mode + onboarded + confirmed currency + 3 pending -> schedules repeating daily prompt.
        let scheduledClient = MockNotificationCenterClient()
        PrimaryCurrencySettings.confirm("INR", in: defaults)
        await DailySyncNotificationManager.refreshDailySchedule(
            pendingCount: 3,
            now: now,
            defaults: defaults,
            calendar: utcCalendar,
            client: scheduledClient
        )
        XCTAssertEqual(scheduledClient.addedRequests.count, 1)
        let request = try XCTUnwrap(scheduledClient.addedRequests.first)
        XCTAssertEqual(request.identifier, DailySyncNotificationManager.dailyPromptRequestID)
        XCTAssertEqual(request.content.title, "Daily transaction sync")
        XCTAssertEqual(request.content.body, "3 alerts waiting to sync locally.")
        XCTAssertEqual(request.content.categoryIdentifier, DailySyncNotificationManager.categoryIdentifier)
        let trigger = try XCTUnwrap(request.trigger as? UNCalendarNotificationTrigger)
        XCTAssertTrue(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.hour, 21)
        XCTAssertEqual(trigger.dateComponents.minute, 15)
        XCTAssertNil(trigger.dateComponents.year)
        XCTAssertNil(trigger.dateComponents.month)
        XCTAssertNil(trigger.dateComponents.day)
    }

    @MainActor
    func testInstantOutcomeNotificationIsSilentOnRejectedAndPostsCountOnlyForActionableOutcomes() async {
        let client = MockNotificationCenterClient()
        await DailySyncNotificationManager.postInstantOutcomeNotification(for: .rejected, client: client)
        await DailySyncNotificationManager.postInstantOutcomeNotification(for: .queued, client: client)
        await DailySyncNotificationManager.postInstantOutcomeNotification(for: .alreadyProcessing, client: client)
        await DailySyncNotificationManager.postInstantOutcomeNotification(for: .processingIncomplete, client: client)
        XCTAssertTrue(client.addedRequests.isEmpty)

        await DailySyncNotificationManager.postInstantOutcomeNotification(for: .imported, client: client)
        await DailySyncNotificationManager.postInstantOutcomeNotification(for: .needsReview, client: client)
        await DailySyncNotificationManager.postInstantOutcomeNotification(for: .duplicate, client: client)
        XCTAssertEqual(client.addedRequests.count, 3)
        XCTAssertEqual(client.addedRequests[0].content.body, "1 alert saved locally.")
        XCTAssertEqual(client.addedRequests[1].content.body, "1 alert saved for review locally.")
        XCTAssertEqual(client.addedRequests[2].content.body, "1 similar alert saved for duplicate review.")
    }

    @MainActor
    func testRegisterCategoriesExposesBackgroundSyncNowAction() throws {
        let client = MockNotificationCenterClient()
        DailySyncNotificationManager.registerCategories(client: client)

        let category = try XCTUnwrap(
            client.registeredCategories.first {
                $0.identifier == DailySyncNotificationManager.categoryIdentifier
            }
        )
        XCTAssertEqual(category.actions.count, 1)
        let action = try XCTUnwrap(category.actions.first)
        XCTAssertEqual(action.identifier, DailySyncNotificationManager.syncNowActionIdentifier)
        XCTAssertEqual(action.title, "Sync Now")
        XCTAssertEqual(action.options, [])
    }

    @MainActor
    func testImportIntentRespectsManualDailyAndInstantProcessingModes() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let suiteName = "PocketFinancerTests.IntentModes.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: AppPreferenceKey.completedOnboarding)
        PrimaryCurrencySettings.confirm("INR", in: defaults)

        // 1. Manual mode: enqueues without scheduling daily prompt or running extraction.
        AlertProcessingSettings.setMode(.manual, in: defaults)
        let manualDB = try TestFixtures.makeInMemoryDatabase()
        let manualClient = MockNotificationCenterClient()
        let manualReceipt = try await ImportTransactionAlertIntent.execute(
            body: TestFixtures.validBody,
            sender: "SYNTH-BANK",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            defaults: defaults,
            openDatabase: { manualDB },
            notificationClient: manualClient
        )
        XCTAssertEqual(manualReceipt.disposition, .queued)
        XCTAssertTrue(manualClient.addedRequests.isEmpty)
        XCTAssertEqual(AlertIngestionService.pendingAlertCount(in: manualDB.container.mainContext), 1)

        // 2. Daily prompt mode: enqueues and schedules daily reminder with live count.
        AlertProcessingSettings.setMode(.dailyPrompt, in: defaults)
        let dailyDB = try TestFixtures.makeInMemoryDatabase()
        let dailyClient = MockNotificationCenterClient()
        let dailyReceipt = try await ImportTransactionAlertIntent.execute(
            body: TestFixtures.validBody,
            sender: "SYNTH-BANK",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            defaults: defaults,
            openDatabase: { dailyDB },
            notificationClient: dailyClient
        )
        XCTAssertEqual(dailyReceipt.disposition, .queued)
        XCTAssertEqual(dailyClient.addedRequests.count, 1)
        XCTAssertEqual(dailyClient.addedRequests.first?.content.body, "1 alert waiting to sync locally.")

        // 3. Instant mode: runs ingestLive immediately and stays silent on OTP rejection.
        AlertProcessingSettings.setMode(.instant, in: defaults)
        let instantDB = try TestFixtures.makeInMemoryDatabase()
        let instantClient = MockNotificationCenterClient()
        let otpReceipt = try await ImportTransactionAlertIntent.execute(
            body: "Your OTP for login is 884422. Do not share this code.",
            sender: "SYNTH-OTP",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            defaults: defaults,
            openDatabase: { instantDB },
            notificationClient: instantClient
        )
        XCTAssertEqual(otpReceipt.disposition, .rejected)
        XCTAssertTrue(instantClient.addedRequests.isEmpty)

        // Valid alert in Instant mode posts count-only outcome notification (no amounts/merchants).
        let validReceipt = try await ImportTransactionAlertIntent.execute(
            body: TestFixtures.validBody,
            sender: "SYNTH-BANK",
            receivedAt: TestFixtures.receivedAt.addingTimeInterval(60),
            sourceApplication: "Messages",
            defaults: defaults,
            smsExtractor: FixedSmsExtractor(
                rawOutput: try TestFixtures.strictPostedOutput(for: TestFixtures.validBody)),
            extractorEligibilityOverride: true,
            openDatabase: { instantDB },
            notificationClient: instantClient
        )
        XCTAssertEqual(validReceipt.disposition, .imported)
        XCTAssertEqual(instantClient.addedRequests.count, 1)
        let body = instantClient.addedRequests[0].content.body
        XCTAssertEqual(body, "1 alert saved locally.")
        XCTAssertFalse(body.contains("500"))
        XCTAssertFalse(body.contains("Demo Store"))
    }

    @MainActor
    func testBackgroundNotificationSyncProcessesPendingAndPostsCountSummary() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let suiteName = "PocketFinancerTests.BackgroundSync.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: AppPreferenceKey.completedOnboarding)
        PrimaryCurrencySettings.confirm("INR", in: defaults)
        AlertProcessingSettings.setMode(.dailyPrompt, in: defaults)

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

        let client = MockNotificationCenterClient()
        let coordinator = AlertSyncCoordinator()
        let summary = await coordinator.runBackgroundNotificationSync(
            softBudgetSeconds: 15,
            openDatabase: { database },
            defaults: defaults,
            notificationClient: client
        )

        let unwrappedSummary = try XCTUnwrap(summary)
        XCTAssertEqual(unwrappedSummary.processed, 1)
        XCTAssertEqual(unwrappedSummary.rejected, 1)
        XCTAssertEqual(unwrappedSummary.remaining, 0)
        XCTAssertFalse(unwrappedSummary.stoppedEarly)
        XCTAssertEqual(client.addedRequests.count, 1)
        XCTAssertEqual(client.addedRequests[0].identifier, DailySyncNotificationManager.syncSummaryNotificationID)
        XCTAssertEqual(client.addedRequests[0].content.body, "1 skipped.")
    }
}
