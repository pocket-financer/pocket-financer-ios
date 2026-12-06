import Foundation
import Observation
import SwiftData
import UIKit
import os

private nonisolated final class BackgroundTaskExpirationFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isExpired: Bool {
        state.withLock { $0 }
    }

    func markExpired() {
        state.withLock { $0 = true }
    }
}

@Observable
@MainActor
final class AlertSyncCoordinator {
    static let shared = AlertSyncCoordinator()
    nonisolated static let backgroundSoftBudgetSeconds: TimeInterval = 20

    private(set) var isSyncing = false
    private(set) var lastSyncNotice: String?
    private(set) var pendingNotificationLaunchSync = false

    private var foregroundSyncTask: Task<Void, Never>?
    private var noticeDismissTask: Task<Void, Never>?

    func requestForegroundSyncOnOpen() {
        pendingNotificationLaunchSync = true
    }

    func consumeNotificationLaunchSync() -> Bool {
        guard pendingNotificationLaunchSync else { return false }
        pendingNotificationLaunchSync = false
        return true
    }

    func dismissNotice() {
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        lastSyncNotice = nil
    }

    func cancelForegroundSync(liveEngine: LiveEngineCoordinator?) {
        foregroundSyncTask?.cancel()
        foregroundSyncTask = nil
        liveEngine?.stopActiveProcessing()
        isSyncing = false
    }

    func reset() {
        foregroundSyncTask?.cancel()
        foregroundSyncTask = nil
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        isSyncing = false
        lastSyncNotice = nil
        pendingNotificationLaunchSync = false
    }

    func startForegroundSync(
        context: ModelContext,
        liveEngine: LiveEngineCoordinator?,
        defaults: UserDefaults = .standard,
        notificationClient: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) {
        if isSyncing || (liveEngine?.isActive ?? false) {
            if liveEngine?.isActive == true {
                liveEngine?.presentInspector()
            }
            return
        }

        guard PrimaryCurrencySettings.snapshot(in: defaults).isConfirmed else {
            showNotice("Confirm your primary currency before syncing waiting alerts.")
            return
        }

        let waitingCount = AlertIngestionService.pendingAlertCount(in: context)
        guard waitingCount > 0 else {
            showNotice("All caught up — no waiting alerts to sync.")
            Task {
                await DailySyncNotificationManager.refreshDailySchedule(
                    pendingCount: 0,
                    defaults: defaults,
                    client: notificationClient
                )
            }
            return
        }

        dismissNotice()
        isSyncing = true
        let sessionToken = liveEngine?.beginSession()

        let task = Task { @MainActor [weak self] in
            let service = AlertIngestionService(
                context: context,
                liveObserver: liveEngine?.makeIngestionObserver(sessionToken: sessionToken)
            )
            var totalProcessed = 0
            var totalImported = 0
            var totalNeedsReview = 0
            var totalRejected = 0
            var totalDuplicates = 0
            var stoppedEarly = false

            while !Task.isCancelled {
                let batch = await service.processPendingBatch(limit: 8)
                totalProcessed += batch.processed
                totalImported += batch.imported
                totalNeedsReview += batch.needsReview
                totalRejected += batch.rejected
                totalDuplicates += batch.duplicates
                if batch.stoppedEarly {
                    stoppedEarly = true
                    break
                }
                if batch.processed == 0 || batch.remaining == 0 {
                    break
                }
                await Task.yield()
            }

            let remaining = AlertIngestionService.pendingAlertCount(in: context)
            if let sessionToken {
                liveEngine?.finishSession(sessionToken)
            }
            self?.isSyncing = false
            self?.foregroundSyncTask = nil

            await DailySyncNotificationManager.refreshDailySchedule(
                pendingCount: remaining,
                defaults: defaults,
                client: notificationClient
            )

            guard !Task.isCancelled else { return }
            let summary = PendingProcessingSummary(
                processed: totalProcessed,
                imported: totalImported,
                needsReview: totalNeedsReview,
                rejected: totalRejected,
                duplicates: totalDuplicates,
                remaining: remaining,
                stoppedEarly: stoppedEarly
            )
            self?.showNotice(summary.notificationBody)
        }

        foregroundSyncTask = task
        if let sessionToken {
            liveEngine?.registerTask(task, for: sessionToken)
        }
    }

    @discardableResult
    func runBackgroundNotificationSync(
        softBudgetSeconds: TimeInterval = AlertSyncCoordinator.backgroundSoftBudgetSeconds,
        smsExtractor: any FoundationSmsExtracting = FoundationSmsExtractor(),
        openDatabase: @MainActor () async throws -> AppDatabase = {
            try await AppDatabase.openShared()
        },
        defaults: UserDefaults = .standard,
        notificationClient: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async -> PendingProcessingSummary? {
        let expirationFlag = BackgroundTaskExpirationFlag()
        var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(
            withName: "pocketfinancer.daily-sync-action"
        ) {
            expirationFlag.markExpired()
        }
        defer {
            if backgroundTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTaskID)
            }
        }

        guard
            defaults.bool(forKey: AppPreferenceKey.completedOnboarding),
            PrimaryCurrencySettings.snapshot(in: defaults).isConfirmed
        else {
            return nil
        }

        let database: AppDatabase
        do {
            database = try await openDatabase()
            try database.refreshFileProtection()
        } catch {
            return nil
        }

        let deadline = Date.now.addingTimeInterval(max(0, softBudgetSeconds))
        let service = AlertIngestionService(
            context: database.container.mainContext,
            smsExtractor: smsExtractor
        )
        let rawSummary = await service.processPendingBatch(
            limit: 50,
            includeNeedsReview: false,
            shouldContinue: {
                !expirationFlag.isExpired && Date.now < deadline
            }
        )

        let finalSummary = PendingProcessingSummary(
            processed: rawSummary.processed,
            imported: rawSummary.imported,
            needsReview: rawSummary.needsReview,
            rejected: rawSummary.rejected,
            duplicates: rawSummary.duplicates,
            remaining: rawSummary.remaining,
            stoppedEarly: rawSummary.stoppedEarly || rawSummary.remaining > 0
        )

        if finalSummary.processed > 0 || finalSummary.remaining > 0 {
            await DailySyncNotificationManager.postBatchSummaryNotification(
                finalSummary,
                client: notificationClient
            )
        }
        await DailySyncNotificationManager.refreshDailySchedule(
            pendingCount: finalSummary.remaining,
            defaults: defaults,
            client: notificationClient
        )
        return finalSummary
    }

    private func showNotice(_ message: String) {
        noticeDismissTask?.cancel()
        lastSyncNotice = message
        noticeDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.lastSyncNotice = nil
            self?.noticeDismissTask = nil
        }
    }
}
