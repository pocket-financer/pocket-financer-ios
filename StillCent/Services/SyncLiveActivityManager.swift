import ActivityKit
import Foundation

nonisolated enum SyncLiveActivityDismissal: Equatable, Sendable {
    case immediate
    case after(TimeInterval)

    var activityUIDismissalPolicy: ActivityUIDismissalPolicy {
        switch self {
        case .immediate:
            .immediate
        case .after(let delay):
            .after(.now.addingTimeInterval(max(0, delay)))
        }
    }
}

nonisolated struct SyncLiveActivityDescriptor: Equatable, Sendable {
    let id: String
    let phase: SyncProgressPhase
}

@MainActor
protocol SyncLiveActivityClient {
    var areActivitiesEnabled: Bool { get }

    func existingActivities() -> [SyncLiveActivityDescriptor]

    func startActivity(
        attributes: SyncProgressActivityAttributes,
        state: SyncProgressActivityAttributes.ContentState,
        staleDate: Date?
    ) throws -> String

    func updateActivity(
        id: String,
        state: SyncProgressActivityAttributes.ContentState,
        staleDate: Date?
    ) async

    func endActivity(
        id: String,
        state: SyncProgressActivityAttributes.ContentState?,
        dismissal: SyncLiveActivityDismissal
    ) async
}

@MainActor
struct LiveSyncActivityClient: SyncLiveActivityClient {
    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func existingActivities() -> [SyncLiveActivityDescriptor] {
        Activity<SyncProgressActivityAttributes>.activities.map { activity in
            SyncLiveActivityDescriptor(
                id: activity.id,
                phase: activity.content.state.phase
            )
        }
    }

    func startActivity(
        attributes: SyncProgressActivityAttributes,
        state: SyncProgressActivityAttributes.ContentState,
        staleDate: Date?
    ) throws -> String {
        let content = ActivityContent(state: state, staleDate: staleDate)
        let activity = try Activity.request(
            attributes: attributes,
            content: content,
            pushType: nil
        )
        return activity.id
    }

    func updateActivity(
        id: String,
        state: SyncProgressActivityAttributes.ContentState,
        staleDate: Date?
    ) async {
        await Self.performUpdate(id: id, state: state, staleDate: staleDate)
    }

    func endActivity(
        id: String,
        state: SyncProgressActivityAttributes.ContentState?,
        dismissal: SyncLiveActivityDismissal
    ) async {
        await Self.performEnd(id: id, state: state, dismissal: dismissal)
    }

    private nonisolated static func performUpdate(
        id: String,
        state: SyncProgressActivityAttributes.ContentState,
        staleDate: Date?
    ) async {
        guard let activity = Activity<SyncProgressActivityAttributes>.activities.first(where: { $0.id == id }) else {
            return
        }
        guard activity.activityState != .ended && activity.activityState != .dismissed else { return }
        let content = ActivityContent(state: state, staleDate: staleDate)
        await activity.update(content)
    }

    private nonisolated static func performEnd(
        id: String,
        state: SyncProgressActivityAttributes.ContentState?,
        dismissal: SyncLiveActivityDismissal
    ) async {
        guard let activity = Activity<SyncProgressActivityAttributes>.activities.first(where: { $0.id == id }) else {
            return
        }
        let content = state.map { ActivityContent(state: $0, staleDate: nil) }
        await activity.end(content, dismissalPolicy: dismissal.activityUIDismissalPolicy)
    }
}

@MainActor
final class SyncLiveActivityManager {
    static let shared = SyncLiveActivityManager()
    nonisolated static let defaultMinimumUpdateInterval: TimeInterval = 0.5
    nonisolated static let defaultCompletionDismissalDelay: TimeInterval = 8
    nonisolated static let defaultSyncingStaleInterval: TimeInterval = 120

    private let client: any SyncLiveActivityClient
    private let minimumUpdateInterval: TimeInterval
    private let completionDismissalDelay: TimeInterval
    private let syncingStaleInterval: TimeInterval
    private let now: @MainActor () -> Date

    private(set) var activeActivityID: String?
    private(set) var lastPublishedState: SyncProgressActivityAttributes.ContentState?
    private var lastProgressUpdateAt: Date?
    private var updateEpoch: UInt64 = 0
    private var pendingOperation: Task<Void, Never>?

    var isActivityActive: Bool { activeActivityID != nil }

    init(
        client: any SyncLiveActivityClient = LiveSyncActivityClient(),
        minimumUpdateInterval: TimeInterval = SyncLiveActivityManager.defaultMinimumUpdateInterval,
        completionDismissalDelay: TimeInterval = SyncLiveActivityManager.defaultCompletionDismissalDelay,
        syncingStaleInterval: TimeInterval = SyncLiveActivityManager.defaultSyncingStaleInterval,
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.client = client
        self.minimumUpdateInterval = max(0, minimumUpdateInterval)
        self.completionDismissalDelay = max(0, completionDismissalDelay)
        self.syncingStaleInterval = max(1, syncingStaleInterval)
        self.now = now
    }

    func startOrResumeSync(totalCount: Int) async {
        updateEpoch &+= 1
        let initialState = SyncProgressActivityAttributes.ContentState(
            phase: .syncing,
            processedCount: 0,
            totalCount: totalCount,
            importedCount: 0,
            needsReviewCount: 0,
            remainingCount: totalCount
        )

        await enqueueClientWork { [self] in
            let existing = client.existingActivities()
            let canResumeExistingPaused =
                activeActivityID != nil
                && lastPublishedState?.phase == .paused
                && existing.contains { $0.id == activeActivityID && $0.phase == .paused }

            guard client.areActivitiesEnabled else {
                for descriptor in existing {
                    await client.endActivity(id: descriptor.id, state: nil, dismissal: .immediate)
                }
                clearTracking()
                return
            }

            if canResumeExistingPaused, let resumedID = activeActivityID {
                for descriptor in existing where descriptor.id != resumedID {
                    await client.endActivity(id: descriptor.id, state: nil, dismissal: .immediate)
                }
                let currentTime = now()
                lastPublishedState = initialState
                lastProgressUpdateAt = currentTime
                await client.updateActivity(
                    id: resumedID,
                    state: initialState,
                    staleDate: currentTime.addingTimeInterval(syncingStaleInterval)
                )
                return
            }

            for descriptor in existing {
                await client.endActivity(id: descriptor.id, state: nil, dismissal: .immediate)
            }
            clearTracking()

            let currentTime = now()
            let attributes = SyncProgressActivityAttributes(startedAt: currentTime)
            do {
                let id = try client.startActivity(
                    attributes: attributes,
                    state: initialState,
                    staleDate: currentTime.addingTimeInterval(syncingStaleInterval)
                )
                activeActivityID = id
                lastPublishedState = initialState
                lastProgressUpdateAt = currentTime
            } catch {
                clearTracking()
            }
        }
    }

    func scheduleProgressUpdate(
        processedCount: Int,
        totalCount: Int,
        importedCount: Int,
        needsReviewCount: Int,
        remainingCount: Int
    ) {
        guard let targetID = activeActivityID else { return }
        guard lastPublishedState?.phase == .syncing else { return }

        let nextState = SyncProgressActivityAttributes.ContentState(
            phase: .syncing,
            processedCount: processedCount,
            totalCount: totalCount,
            importedCount: importedCount,
            needsReviewCount: needsReviewCount,
            remainingCount: remainingCount
        )
        guard nextState != lastPublishedState else { return }

        let currentTime = now()
        if let lastProgressUpdateAt,
            currentTime.timeIntervalSince(lastProgressUpdateAt) < minimumUpdateInterval
        {
            return
        }

        lastPublishedState = nextState
        lastProgressUpdateAt = currentTime
        let expectedEpoch = updateEpoch
        let staleDate = currentTime.addingTimeInterval(syncingStaleInterval)

        Task { @MainActor [weak self] in
            await self?.enqueueClientWork {
                guard let self else { return }
                guard self.updateEpoch == expectedEpoch, self.activeActivityID == targetID else { return }
                await self.client.updateActivity(
                    id: targetID,
                    state: nextState,
                    staleDate: staleDate
                )
            }
        }
    }

    func updateProgress(
        processedCount: Int,
        totalCount: Int,
        importedCount: Int,
        needsReviewCount: Int,
        remainingCount: Int,
        force: Bool = false
    ) async {
        guard let targetID = activeActivityID else { return }
        guard lastPublishedState?.phase == .syncing else { return }

        let nextState = SyncProgressActivityAttributes.ContentState(
            phase: .syncing,
            processedCount: processedCount,
            totalCount: totalCount,
            importedCount: importedCount,
            needsReviewCount: needsReviewCount,
            remainingCount: remainingCount
        )
        guard nextState != lastPublishedState else { return }

        let currentTime = now()
        if !force,
            let lastProgressUpdateAt,
            currentTime.timeIntervalSince(lastProgressUpdateAt) < minimumUpdateInterval
        {
            return
        }

        lastPublishedState = nextState
        lastProgressUpdateAt = currentTime
        let expectedEpoch = updateEpoch
        let staleDate = currentTime.addingTimeInterval(syncingStaleInterval)

        await enqueueClientWork { [self] in
            guard updateEpoch == expectedEpoch, activeActivityID == targetID else { return }
            await client.updateActivity(
                id: targetID,
                state: nextState,
                staleDate: staleDate
            )
        }
    }

    func pauseSync(
        processedCount: Int,
        totalCount: Int,
        importedCount: Int,
        needsReviewCount: Int,
        remainingCount: Int
    ) async {
        updateEpoch &+= 1
        let pausedState = SyncProgressActivityAttributes.ContentState(
            phase: .paused,
            processedCount: processedCount,
            totalCount: totalCount,
            importedCount: importedCount,
            needsReviewCount: needsReviewCount,
            remainingCount: remainingCount
        )

        await enqueueClientWork { [self] in
            guard let targetID = activeActivityID else { return }
            guard lastPublishedState != pausedState else { return }
            lastPublishedState = pausedState
            lastProgressUpdateAt = now()
            await client.updateActivity(
                id: targetID,
                state: pausedState,
                staleDate: nil
            )
        }
    }

    func completeSync(
        processedCount: Int,
        totalCount: Int,
        importedCount: Int,
        needsReviewCount: Int,
        remainingCount: Int
    ) async {
        updateEpoch &+= 1
        let completedState = SyncProgressActivityAttributes.ContentState(
            phase: .completed,
            processedCount: processedCount,
            totalCount: totalCount,
            importedCount: importedCount,
            needsReviewCount: needsReviewCount,
            remainingCount: remainingCount
        )

        await enqueueClientWork { [self] in
            guard let targetID = activeActivityID else {
                clearTracking()
                return
            }
            clearTracking()
            lastPublishedState = completedState
            await client.endActivity(
                id: targetID,
                state: completedState,
                dismissal: .after(completionDismissalDelay)
            )
        }
    }

    func cancelSync() async {
        updateEpoch &+= 1
        await enqueueClientWork { [self] in
            let targetID = activeActivityID
            let existing = client.existingActivities()
            clearTracking()
            if let targetID {
                await client.endActivity(id: targetID, state: nil, dismissal: .immediate)
            }
            for descriptor in existing where descriptor.id != targetID && descriptor.phase != .completed {
                await client.endActivity(id: descriptor.id, state: nil, dismissal: .immediate)
            }
        }
    }

    func endPausedIfNeeded(remainingCount: Int) async {
        updateEpoch &+= 1
        await enqueueClientWork { [self] in
            let existing = client.existingActivities()
            let targetID = activeActivityID
            if remainingCount == 0 {
                clearTracking()
                if let targetID {
                    await client.endActivity(id: targetID, state: nil, dismissal: .immediate)
                }
                for descriptor in existing where descriptor.id != targetID && descriptor.phase == .paused {
                    await client.endActivity(id: descriptor.id, state: nil, dismissal: .immediate)
                }
            } else if let targetID, lastPublishedState?.phase == .paused {
                let stillExists = existing.contains { $0.id == targetID }
                if !stillExists {
                    clearTracking()
                }
            }
        }
    }

    func reconcileStaleActivities(endingCompleted: Bool = false) async {
        updateEpoch &+= 1
        await enqueueClientWork { [self] in
            let existing = client.existingActivities()
            for descriptor in existing {
                if descriptor.id == activeActivityID {
                    continue
                }
                if !endingCompleted, descriptor.phase == .completed, lastPublishedState?.phase == .completed {
                    continue
                }
                await client.endActivity(id: descriptor.id, state: nil, dismissal: .immediate)
            }
            if let activeActivityID,
                !existing.contains(where: { $0.id == activeActivityID })
            {
                clearTracking()
            }
        }
    }

    func reset() {
        updateEpoch &+= 1
        clearTracking()
        Task { @MainActor [weak self] in
            await self?.enqueueClientWork {
                guard let self else { return }
                for descriptor in self.client.existingActivities() {
                    await self.client.endActivity(
                        id: descriptor.id,
                        state: nil,
                        dismissal: .immediate
                    )
                }
            }
        }
    }

    private func clearTracking() {
        activeActivityID = nil
        lastPublishedState = nil
        lastProgressUpdateAt = nil
    }

    private func enqueueClientWork(_ work: @escaping @MainActor () async -> Void) async {
        let previous = pendingOperation
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        pendingOperation = task
        await task.value
    }
}
