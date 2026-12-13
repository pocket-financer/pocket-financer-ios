import Foundation
import Observation
import SwiftData
import SwiftUI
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

@MainActor
protocol SyncBackgroundTaskManaging {
    func beginBackgroundTask(
        named name: String,
        expirationHandler: @escaping @Sendable () -> Void
    ) -> UIBackgroundTaskIdentifier

    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier)
}

@MainActor
struct LiveSyncBackgroundTaskManager: SyncBackgroundTaskManaging {
    func beginBackgroundTask(
        named name: String,
        expirationHandler: @escaping @Sendable () -> Void
    ) -> UIBackgroundTaskIdentifier {
        UIApplication.shared.beginBackgroundTask(withName: name, expirationHandler: expirationHandler)
    }

    func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        UIApplication.shared.endBackgroundTask(identifier)
    }
}

@MainActor
private final class SyncProgressTracker {
    private(set) var totalProcessed = 0
    private(set) var totalImported = 0
    private(set) var totalNeedsReview = 0
    private(set) var totalRejected = 0
    private(set) var totalDuplicates = 0
    private(set) var inBatchFinished = 0
    private(set) var expectedTotal: Int

    var currentProcessed: Int { totalProcessed + inBatchFinished }
    var currentTotal: Int { max(expectedTotal, currentProcessed) }

    init(totalCount: Int) {
        self.expectedTotal = max(0, totalCount)
    }

    func recordInBatchFinish() {
        inBatchFinished += 1
    }

    func commitBatch(_ batch: PendingProcessingSummary) {
        inBatchFinished = 0
        totalProcessed += batch.processed
        totalImported += batch.imported
        totalNeedsReview += batch.needsReview
        totalRejected += batch.rejected
        totalDuplicates += batch.duplicates
        expectedTotal = max(expectedTotal, totalProcessed + batch.remaining)
    }

    func updateTotal(_ total: Int) {
        expectedTotal = max(expectedTotal, total)
    }
}

@Observable
@MainActor
final class AlertSyncCoordinator {
    static let shared = AlertSyncCoordinator()
    nonisolated static let backgroundSoftBudgetSeconds: TimeInterval = 20

    private(set) var isSyncing = false
    private(set) var isPausedForBackgroundExpiration = false
    private(set) var lastSyncNotice: String?
    private(set) var pendingNotificationLaunchSync = false

    private let liveActivityManager: SyncLiveActivityManager
    private let backgroundTaskManager: any SyncBackgroundTaskManaging
    private var foregroundSyncTask: Task<Void, Never>?
    private var noticeDismissTask: Task<Void, Never>?
    private var isSceneActive = true
    private var shouldResumePausedSyncWhenIdle = false
    private var activeSyncSessionID: UUID?
    private var activeExpirationFlag: BackgroundTaskExpirationFlag?
    private var activeBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    init(
        liveActivityManager: SyncLiveActivityManager = .shared,
        backgroundTaskManager: any SyncBackgroundTaskManaging = LiveSyncBackgroundTaskManager()
    ) {
        self.liveActivityManager = liveActivityManager
        self.backgroundTaskManager = backgroundTaskManager
    }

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

    func handleSceneDidLeaveActive() {
        isSceneActive = false
    }

    func handleSceneDidBecomeActive(
        context: ModelContext,
        liveEngine: LiveEngineCoordinator?,
        completedOnboarding: Bool = true,
        confirmedPrimaryCurrency: String? = PrimaryCurrencySettings.confirmedCode,
        defaults: UserDefaults = .standard,
        notificationClient: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient(),
        smsExtractor: any AlertExtracting = FoundationSmsExtractor(),
        extractorEligibilityOverride: Bool? = nil
    ) {
        isSceneActive = true

        if PendingAlertDrainPolicy.shouldStartForegroundSync(
            completedOnboarding: completedOnboarding,
            scenePhase: .active,
            confirmedPrimaryCurrency: confirmedPrimaryCurrency,
            isExplicitSyncRequest: pendingNotificationLaunchSync
        ),
            consumeNotificationLaunchSync()
        {
            startForegroundSync(
                context: context,
                liveEngine: liveEngine,
                defaults: defaults,
                notificationClient: notificationClient,
                smsExtractor: smsExtractor,
                extractorEligibilityOverride: extractorEligibilityOverride
            )
            return
        }

        if isSyncing {
            if activeExpirationFlag?.isExpired == true {
                shouldResumePausedSyncWhenIdle = true
            }
            return
        }

        if isPausedForBackgroundExpiration {
            isPausedForBackgroundExpiration = false
            let remaining = AlertIngestionService.pendingAlertCount(in: context)
            if remaining > 0,
                completedOnboarding,
                PrimaryCurrencySettings.normalizedSupportedCode(confirmedPrimaryCurrency) != nil
            {
                startForegroundSync(
                    context: context,
                    liveEngine: liveEngine,
                    defaults: defaults,
                    notificationClient: notificationClient,
                    smsExtractor: smsExtractor,
                    extractorEligibilityOverride: extractorEligibilityOverride
                )
            } else {
                Task { @MainActor [liveActivityManager] in
                    await liveActivityManager.endPausedIfNeeded(remainingCount: remaining)
                }
            }
            return
        }

        Task { @MainActor [liveActivityManager] in
            await liveActivityManager.reconcileStaleActivities()
        }
    }

    func cancelForegroundSync(liveEngine: LiveEngineCoordinator?) {
        foregroundSyncTask?.cancel()
        foregroundSyncTask = nil
        liveEngine?.stopActiveProcessing()
        isSyncing = false
        isPausedForBackgroundExpiration = false
        shouldResumePausedSyncWhenIdle = false
        activeSyncSessionID = nil
        activeExpirationFlag = nil
        endActiveBackgroundTaskIfNeeded()
        Task { @MainActor [liveActivityManager] in
            await liveActivityManager.cancelSync()
        }
    }

    func reset() {
        foregroundSyncTask?.cancel()
        foregroundSyncTask = nil
        noticeDismissTask?.cancel()
        noticeDismissTask = nil
        isSyncing = false
        isPausedForBackgroundExpiration = false
        shouldResumePausedSyncWhenIdle = false
        lastSyncNotice = nil
        pendingNotificationLaunchSync = false
        isSceneActive = true
        activeSyncSessionID = nil
        activeExpirationFlag = nil
        endActiveBackgroundTaskIfNeeded()
        liveActivityManager.reset()
    }

    func waitForForegroundSync() async {
        while let task = foregroundSyncTask {
            await task.value
        }
    }

    func startForegroundSync(
        context: ModelContext,
        liveEngine: LiveEngineCoordinator?,
        defaults: UserDefaults = .standard,
        notificationClient: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient(),
        smsExtractor: any AlertExtracting = FoundationSmsExtractor(),
        extractorEligibilityOverride: Bool? = nil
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
            isPausedForBackgroundExpiration = false
            shouldResumePausedSyncWhenIdle = false
            showNotice("All caught up — no waiting alerts to sync.")
            Task { @MainActor [liveActivityManager] in
                await liveActivityManager.endPausedIfNeeded(remainingCount: 0)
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
        isPausedForBackgroundExpiration = false
        shouldResumePausedSyncWhenIdle = false

        let syncSessionID = UUID()
        activeSyncSessionID = syncSessionID
        let expirationFlag = BackgroundTaskExpirationFlag()
        activeExpirationFlag = expirationFlag
        let progressTracker = SyncProgressTracker(totalCount: waitingCount)

        endActiveBackgroundTaskIfNeeded()
        activeBackgroundTaskID = backgroundTaskManager.beginBackgroundTask(
            named: "pocketfinancer.foreground-sync"
        ) { [weak self] in
            expirationFlag.markExpired()
            Task { @MainActor [weak self] in
                await self?.handleBackgroundExpiration(
                    sessionID: syncSessionID,
                    progress: progressTracker
                )
            }
        }

        let sessionToken = liveEngine?.beginSession()

        let task = Task { @MainActor [weak self] in
            guard let self else { return }

            await liveActivityManager.startOrResumeSync(totalCount: waitingCount)

            let engineObserver = liveEngine?.makeIngestionObserver(sessionToken: sessionToken)
            let composedObserver = AlertIngestionLiveObserver(
                onStart: { alertID, sender, body, batchIndex, batchTotal in
                    engineObserver?.onStart(alertID, sender, body, batchIndex, batchTotal)
                },
                onFinish: { [weak self] alertID in
                    engineObserver?.onFinish(alertID)
                    guard let self, !Task.isCancelled, !expirationFlag.isExpired else { return }
                    progressTracker.recordInBatchFinish()
                    let processed = progressTracker.currentProcessed
                    let total = progressTracker.currentTotal
                    let remaining = max(0, total - processed)
                    self.liveActivityManager.scheduleProgressUpdate(
                        processedCount: processed,
                        totalCount: total,
                        importedCount: progressTracker.totalImported,
                        needsReviewCount: progressTracker.totalNeedsReview,
                        remainingCount: remaining
                    )
                },
                makeStageObserver: { alertID in
                    engineObserver?.makeStageObserver(alertID) ?? NoOpSmsProcessingObserver()
                },
                onSourceMetadata: { alertID, channel, sourceApp in
                    engineObserver?.onSourceMetadata?(alertID, channel, sourceApp)
                }
            )

            let service = AlertIngestionService(
                context: context,
                smsExtractor: smsExtractor,
                extractorEligibilityOverride: extractorEligibilityOverride,
                liveObserver: composedObserver
            )
            var stoppedEarly = false

            while !Task.isCancelled && !expirationFlag.isExpired {
                let batch = await service.processPendingBatch(
                    limit: 8,
                    shouldContinue: {
                        !Task.isCancelled && !expirationFlag.isExpired
                    }
                )
                progressTracker.commitBatch(batch)
                if expirationFlag.isExpired || Task.isCancelled {
                    stoppedEarly = batch.stoppedEarly || batch.remaining > 0
                    break
                }
                if batch.stoppedEarly {
                    stoppedEarly = true
                    break
                }
                if batch.processed == 0 || batch.remaining == 0 {
                    break
                }
                let updatedTotal = max(
                    progressTracker.currentTotal,
                    progressTracker.totalProcessed + batch.remaining
                )
                progressTracker.updateTotal(updatedTotal)
                await liveActivityManager.updateProgress(
                    processedCount: progressTracker.totalProcessed,
                    totalCount: updatedTotal,
                    importedCount: progressTracker.totalImported,
                    needsReviewCount: progressTracker.totalNeedsReview,
                    remainingCount: batch.remaining
                )
                await Task.yield()
            }

            let remaining = AlertIngestionService.pendingAlertCount(in: context)
            let finalTotal = max(
                progressTracker.currentTotal,
                progressTracker.totalProcessed + remaining
            )
            if let sessionToken {
                liveEngine?.finishSession(sessionToken)
            }
            isSyncing = false
            foregroundSyncTask = nil
            if activeSyncSessionID == syncSessionID {
                activeSyncSessionID = nil
                activeExpirationFlag = nil
                endActiveBackgroundTaskIfNeeded()
            }

            await DailySyncNotificationManager.refreshDailySchedule(
                pendingCount: remaining,
                defaults: defaults,
                client: notificationClient
            )

            if Task.isCancelled {
                isPausedForBackgroundExpiration = false
                shouldResumePausedSyncWhenIdle = false
                await liveActivityManager.cancelSync()
                return
            }

            if expirationFlag.isExpired && remaining > 0 {
                if shouldResumePausedSyncWhenIdle && isSceneActive {
                    shouldResumePausedSyncWhenIdle = false
                    isPausedForBackgroundExpiration = false
                    startForegroundSync(
                        context: context,
                        liveEngine: liveEngine,
                        defaults: defaults,
                        notificationClient: notificationClient,
                        smsExtractor: smsExtractor,
                        extractorEligibilityOverride: extractorEligibilityOverride
                    )
                } else {
                    isPausedForBackgroundExpiration = true
                    await liveActivityManager.pauseSync(
                        processedCount: progressTracker.totalProcessed,
                        totalCount: finalTotal,
                        importedCount: progressTracker.totalImported,
                        needsReviewCount: progressTracker.totalNeedsReview,
                        remainingCount: remaining
                    )
                }
                return
            }

            isPausedForBackgroundExpiration = false
            shouldResumePausedSyncWhenIdle = false
            await liveActivityManager.completeSync(
                processedCount: progressTracker.totalProcessed,
                totalCount: finalTotal,
                importedCount: progressTracker.totalImported,
                needsReviewCount: progressTracker.totalNeedsReview,
                remainingCount: remaining
            )
            let summary = PendingProcessingSummary(
                processed: progressTracker.totalProcessed,
                imported: progressTracker.totalImported,
                needsReview: progressTracker.totalNeedsReview,
                rejected: progressTracker.totalRejected,
                duplicates: progressTracker.totalDuplicates,
                remaining: remaining,
                stoppedEarly: stoppedEarly
            )
            showNotice(summary.notificationBody)
        }

        foregroundSyncTask = task
        if let sessionToken {
            liveEngine?.registerTask(task, for: sessionToken)
        }
    }

    @discardableResult
    func runBackgroundNotificationSync(
        softBudgetSeconds: TimeInterval = AlertSyncCoordinator.backgroundSoftBudgetSeconds,
        smsExtractor: any AlertExtracting = FoundationSmsExtractor(),
        openDatabase: @MainActor () async throws -> AppDatabase = {
            try await AppDatabase.openShared()
        },
        defaults: UserDefaults = .standard,
        notificationClient: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async -> PendingProcessingSummary? {
        guard !isSyncing else { return nil }
        isSyncing = true
        defer { isSyncing = false }

        let expirationFlag = BackgroundTaskExpirationFlag()
        var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
        backgroundTaskID = backgroundTaskManager.beginBackgroundTask(
            named: "pocketfinancer.daily-sync-action"
        ) {
            expirationFlag.markExpired()
        }
        defer {
            if backgroundTaskID != .invalid {
                backgroundTaskManager.endBackgroundTask(backgroundTaskID)
            }
        }

        guard
            defaults.bool(forKey: AppPreferenceKey.completedOnboarding),
            PrimaryCurrencySettings.snapshot(in: defaults).isConfirmed
        else {
            await DailySyncNotificationManager.postSyncUnavailableNotification(
                client: notificationClient
            )
            return nil
        }

        let database: AppDatabase
        do {
            database = try await openDatabase()
            try database.refreshFileProtection()
        } catch {
            await DailySyncNotificationManager.postSyncUnavailableNotification(
                client: notificationClient
            )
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
        if finalSummary.remaining == 0 {
            await liveActivityManager.endPausedIfNeeded(remainingCount: 0)
        }
        return finalSummary
    }

    private func handleBackgroundExpiration(
        sessionID: UUID,
        progress: SyncProgressTracker
    ) async {
        guard activeSyncSessionID == sessionID else { return }
        let processed = progress.currentProcessed
        let total = progress.currentTotal
        let remaining = max(0, total - processed)
        if remaining > 0 {
            isPausedForBackgroundExpiration = true
            await liveActivityManager.pauseSync(
                processedCount: processed,
                totalCount: total,
                importedCount: progress.totalImported,
                needsReviewCount: progress.totalNeedsReview,
                remainingCount: remaining
            )
        }
        if activeSyncSessionID == sessionID {
            endActiveBackgroundTaskIfNeeded()
        }
    }

    private func endActiveBackgroundTaskIfNeeded() {
        guard activeBackgroundTaskID != .invalid else { return }
        let taskID = activeBackgroundTaskID
        activeBackgroundTaskID = .invalid
        backgroundTaskManager.endBackgroundTask(taskID)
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
