import CoreFoundation
import Foundation
import SwiftData

enum IngestionDisposition: String, Sendable {
    case imported
    case queued
    case alreadyProcessing = "already_processing"
    case processingIncomplete = "processing_incomplete"
    case needsReview
    case rejected
    case duplicate
    case ignoredEmpty = "ignored_empty"
    case ignoredSelf = "ignored_self"
}

struct IngestionReceipt: Equatable, Sendable {
    let alertID: UUID
    let disposition: IngestionDisposition

    nonisolated var safeDialog: String {
        switch disposition {
        case .imported:
            "Transaction imported locally."
        case .queued:
            "Alert saved locally for processing later."
        case .alreadyProcessing:
            "This saved alert is already being processed locally. No second model attempt was started."
        case .processingIncomplete:
            "Alert saved locally, but processing did not finish. Its evidence remains available for retry."
        case .needsReview:
            "Alert saved and marked for review."
        case .rejected:
            "Alert checked locally. No transaction was added."
        case .duplicate:
            "A similar alert was saved for duplicate review. Its original evidence was preserved."
        case .ignoredEmpty:
            "Ignored empty alert message."
        case .ignoredSelf:
            "Ignored notification from Pocket Financer."
        }
    }
}

struct PendingProcessingSummary: Equatable, Sendable {
    let processed: Int
    let imported: Int
    let needsReview: Int
    let rejected: Int
    let duplicates: Int
    let remaining: Int
    let stoppedEarly: Bool

    nonisolated var notificationTitle: String {
        if stoppedEarly && remaining > 0 {
            return "Transaction sync paused"
        }
        if processed == 0 {
            return "No alerts synced"
        }
        return "Transaction sync complete"
    }

    nonisolated var notificationBody: String {
        var parts: [String] = []
        if imported > 0 {
            parts.append("\(imported) saved locally")
        }
        if needsReview > 0 {
            parts.append("\(needsReview) for review")
        }
        if duplicates > 0 {
            parts.append("\(duplicates) duplicate\(duplicates == 1 ? "" : "s")")
        }
        if rejected > 0 {
            parts.append("\(rejected) skipped")
        }
        if stoppedEarly && remaining > 0 {
            let lead = parts.isEmpty ? "0 synced" : parts.joined(separator: ", ")
            return "\(lead) · \(remaining) remaining. Tap to finish in app."
        }
        if parts.isEmpty {
            return "No pending alerts needed processing."
        }
        return parts.joined(separator: ", ") + "."
    }
}

enum AlertIngestionError: Error, Equatable {
    case alertNotFound
    case inputTooLarge
    case persistenceFailed
    case storeUnavailable
}

nonisolated struct AlertIngestionLiveObserver: Sendable {
    let onStart: @MainActor @Sendable (UUID, String, String, Int, Int) -> Void
    let onFinish: @MainActor @Sendable (UUID) -> Void
    let makeStageObserver: @MainActor @Sendable (UUID) -> any SmsProcessingObserver
    let onSourceMetadata: (@MainActor @Sendable (UUID, AlertSourceChannel, String?) -> Void)?

    init(
        onStart: @escaping @MainActor @Sendable (UUID, String, String, Int, Int) -> Void,
        onFinish: @escaping @MainActor @Sendable (UUID) -> Void,
        makeStageObserver: @escaping @MainActor @Sendable (UUID) -> any SmsProcessingObserver,
        onSourceMetadata: (@MainActor @Sendable (UUID, AlertSourceChannel, String?) -> Void)? = nil
    ) {
        self.onStart = onStart
        self.onFinish = onFinish
        self.makeStageObserver = makeStageObserver
        self.onSourceMetadata = onSourceMetadata
    }
}

@MainActor
final class AlertIngestionService {
    static let automaticAttemptLimit = 3
    static let maximumBodyBytes = 16_384
    static let maximumSenderBytes = 512
    static let maximumSourceApplicationBytes = 256

    private let context: ModelContext
    private let contextSaver: @MainActor (ModelContext) throws -> Void
    private let smsExtractor: any AlertExtracting
    private let extractorEligibilityOverride: Bool?
    private let liveObserver: AlertIngestionLiveObserver?

    /// Main-actor reentrancy permits another service instance to enter while a parser
    /// request is suspended. A process-wide token prevents a second attempt for the same
    /// durable alert. The epoch invalidates both active claims and queue batches captured
    /// before an owner erase. These values intentionally reset after process restart so a
    /// persisted `.processing` alert can be recovered.
    private struct ProcessingClaim: Equatable, Sendable {
        let token: UUID
        let epoch: UInt64
    }

    private struct OwnerState: Equatable {
        let alertUpdatedAt: Date
        let transactionID: UUID?
        let transactionUpdatedAt: Date?
        let transactionWasEdited: Bool?
    }

    private struct CommittedAlertSync: Sendable {
        let status: AlertStatus
        let lastErrorCode: String?
        let rejectionCode: String?
        let updatedAt: Date
        let erasedEvidence: Bool
    }

    private struct ProcessingAttemptResult: Sendable {
        let receipt: IngestionReceipt
        let didExecute: Bool
    }

    private enum PreparedProcessing {
        case receipt(IngestionReceipt, CommittedAlertSync?)
        case current(SmsOperationSnapshot, SmsOperationClaim, Int, Date)
    }

    private static var processingClaims: [UUID: ProcessingClaim] = [:]
    private static var processingEpoch: UInt64 = 0

    init(
        context: ModelContext,
        contextSaver: @escaping @MainActor (ModelContext) throws -> Void = { try $0.save() },
        smsExtractor: any AlertExtracting = FoundationSmsExtractor(),
        extractorEligibilityOverride: Bool? = nil,
        liveObserver: AlertIngestionLiveObserver? = nil
    ) {
        self.context = context
        self.contextSaver = contextSaver
        self.smsExtractor = smsExtractor
        self.extractorEligibilityOverride = extractorEligibilityOverride
        self.liveObserver = liveObserver
    }

    nonisolated static func isEmptyBody(_ body: String) -> Bool {
        body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func enqueueLive(
        body: String,
        title: String? = nil,
        subtitle: String? = nil,
        sender: String?,
        receivedAt: Date?,
        sourceApplication: String?,
        origin: AlertOrigin,
        sourceChannel: AlertSourceChannel? = nil,
        discardPrefilterExcluded: Bool = false,
        openDatabase: @MainActor () async throws -> AppDatabase = {
            try await AppDatabase.openShared()
        }
    ) async throws -> IngestionReceipt {
        if origin == .shortcut && AlertSourceIdentity.isSelfNotification(sourceApplication: sourceApplication) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredSelf)
        }
        if isEmptyBody(body) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredEmpty)
        }
        let database: AppDatabase
        do {
            database = try await openDatabase()
            try database.refreshFileProtection()
        } catch {
            throw AlertIngestionError.storeUnavailable
        }

        let service = AlertIngestionService(context: database.container.mainContext)
        return try service.enqueue(
            body: body,
            title: title,
            subtitle: subtitle,
            sender: sender,
            receivedAt: receivedAt,
            sourceApplication: sourceApplication,
            origin: origin,
            sourceChannel: sourceChannel,
            discardPrefilterExcluded: discardPrefilterExcluded
        )
    }

    static func ingestLive(
        body: String,
        title: String? = nil,
        subtitle: String? = nil,
        sender: String?,
        receivedAt: Date?,
        sourceApplication: String?,
        origin: AlertOrigin,
        sourceChannel: AlertSourceChannel? = nil,
        smsExtractor: any AlertExtracting = FoundationSmsExtractor(),
        extractorEligibilityOverride: Bool? = nil,
        openDatabase: @MainActor () async throws -> AppDatabase = {
            try await AppDatabase.openShared()
        }
    ) async throws -> IngestionReceipt {
        if origin == .shortcut && AlertSourceIdentity.isSelfNotification(sourceApplication: sourceApplication) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredSelf)
        }
        if isEmptyBody(body) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredEmpty)
        }
        let database: AppDatabase
        do {
            database = try await openDatabase()
            try database.refreshFileProtection()
        } catch {
            throw AlertIngestionError.storeUnavailable
        }

        return try await AlertIngestionService(
            context: database.container.mainContext,
            smsExtractor: smsExtractor,
            extractorEligibilityOverride: extractorEligibilityOverride
        ).ingest(
            body: body,
            title: title,
            subtitle: subtitle,
            sender: sender,
            receivedAt: receivedAt,
            sourceApplication: sourceApplication,
            origin: origin,
            sourceChannel: sourceChannel
        )
    }

    static func pendingAlertCount(in context: ModelContext) -> Int {
        let pendingStatus = AlertStatus.pending.rawValue
        let processingStatus = AlertStatus.processing.rawValue
        let descriptor = FetchDescriptor<InboxAlert>(
            predicate: #Predicate { alert in
                (alert.statusRawValue == pendingStatus
                    || alert.statusRawValue == processingStatus)
                    && alert.rawBody != ""
            }
        )
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    /// Durably saves or deduplicates an alert without invoking the model.
    /// When `discardPrefilterExcluded` is true (used by the Shortcut App Intent enqueue path),
    /// alerts deterministically excluded by `SmsPrefilter` are persisted directly as body-free
    /// tombstones so they never inflate pending counts or trigger daily sync reminders.
    func enqueue(
        body: String,
        title: String? = nil,
        subtitle: String? = nil,
        sender: String?,
        receivedAt: Date?,
        sourceApplication: String?,
        origin: AlertOrigin,
        sourceChannel: AlertSourceChannel? = nil,
        discardPrefilterExcluded: Bool = false
    ) throws -> IngestionReceipt {
        if origin == .shortcut && AlertSourceIdentity.isSelfNotification(sourceApplication: sourceApplication) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredSelf)
        }
        if Self.isEmptyBody(body) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredEmpty)
        }
        let resolvedChannel = AlertSourceIdentity.resolveSourceChannel(
            sourceApplication: sourceApplication,
            title: title,
            subtitle: subtitle,
            origin: origin,
            explicitChannel: sourceChannel
        )
        let canonicalBody = AlertSourceIdentity.canonicalAlertBody(
            body: body,
            title: title,
            subtitle: subtitle,
            sourceApplication: sourceApplication,
            channel: resolvedChannel
        )
        let resolvedSender = sender ?? ""
        let resolvedDate = receivedAt ?? .now
        guard
            canonicalBody.utf8.count <= Self.maximumBodyBytes,
            resolvedSender.utf8.count <= Self.maximumSenderBytes,
            (sourceApplication?.utf8.count ?? 0) <= Self.maximumSourceApplicationBytes
        else {
            throw AlertIngestionError.inputTooLarge
        }
        let digest = AlertSourceIdentity.contentDigest(sender: resolvedSender, body: canonicalBody)
        let sourceIdentity = AlertSourceIdentity.fingerprint(
            sender: resolvedSender,
            body: canonicalBody,
            receivedAt: resolvedDate,
            sourceApplication: sourceApplication
        )

        if let existing = try findAlert(sourceIdentity: sourceIdentity) {
            return IngestionReceipt(
                alertID: existing.id,
                disposition: Self.currentDisposition(for: existing)
            )
        }

        let alert = InboxAlert(
            sourceIdentity: sourceIdentity,
            contentDigest: digest,
            origin: origin,
            sourceApplication: sourceApplication,
            sourceChannel: resolvedChannel,
            sender: resolvedSender,
            rawBody: canonicalBody,
            receivedAt: resolvedDate
        )
        let prefilterExclusion: SmsPrefilter.Reason?
        if discardPrefilterExcluded {
            let evaluation = SmsPrefilter.evaluate(canonicalBody)
            prefilterExclusion = evaluation.decision == .exclude ? evaluation.reason : nil
        } else {
            prefilterExclusion = nil
        }

        if let exclusionReason = prefilterExclusion {
            alert.eraseSensitiveEvidence(now: alert.createdAt)
            alert.status = .rejected
            alert.rejectionCode = "tombstoned_excluded"
            alert.lastErrorCode = "prefilter_\(exclusionReason.rawValue)"
        }

        context.insert(alert)
        let metadataPayload =
            #"{"sender_supplied":\#(sender != nil),"timestamp_supplied":\#(receivedAt != nil),"source_application_supplied":\#(sourceApplication != nil)}"#
        context.insert(
            SmsSourceMetadataEvent(
                sourceAlertID: alert.id,
                sequence: 0,
                kind: "admission_optional_field_presence",
                payloadJSON: metadataPayload,
                occurredAt: alert.createdAt
            ))

        // This is the crash-recovery boundary: evidence is committed before model work,
        // and a successful return always means eligible alerts can be processed later.
        try save()
        return IngestionReceipt(
            alertID: alert.id,
            disposition: prefilterExclusion != nil ? .rejected : .queued
        )
    }

    func ingest(
        body: String,
        title: String? = nil,
        subtitle: String? = nil,
        sender: String?,
        receivedAt: Date?,
        sourceApplication: String?,
        origin: AlertOrigin,
        sourceChannel: AlertSourceChannel? = nil
    ) async throws -> IngestionReceipt {
        let queued = try enqueue(
            body: body,
            title: title,
            subtitle: subtitle,
            sender: sender,
            receivedAt: receivedAt,
            sourceApplication: sourceApplication,
            origin: origin,
            sourceChannel: sourceChannel
        )
        guard queued.disposition == .queued, let alert = try findAlert(id: queued.alertID) else {
            return queued
        }

        do {
            return try await classifyAndProcessIfClaimed(alert, allowBeyondAutomaticAttemptLimit: true)?
                .receipt ?? queued
        } catch {
            // The enqueue save already succeeded. Never tell the foreground owner that
            // evidence was not saved merely because a later processing save failed.
            return IngestionReceipt(alertID: queued.alertID, disposition: .processingIncomplete)
        }
    }

    func retry(
        alertID: UUID,
        parentOperationID: UUID? = nil,
        configurationMode: String = "current"
    ) async throws -> IngestionReceipt {
        guard ["original", "current"].contains(configurationMode) else {
            throw AlertIngestionError.persistenceFailed
        }
        guard let alert = try findAlert(id: alertID) else { throw AlertIngestionError.alertNotFound }
        guard !Self.isEmptyBody(alert.rawBody) else {
            if alert.status == .pending {
                alert.eraseSensitiveEvidence()
                alert.status = .rejected
                alert.rejectionCode = "tombstoned_excluded"
                alert.lastErrorCode = "prefilter_empty"
                try? save()
            }
            return IngestionReceipt(alertID: alert.id, disposition: .rejected)
        }
        do {
            return try await classifyAndProcessIfClaimed(
                alert,
                allowBeyondAutomaticAttemptLimit: true,
                retryParentOperationID: parentOperationID,
                retryConfigurationMode: configurationMode,
                isOwnerRetry: true
            )?.receipt
                ?? IngestionReceipt(alertID: alert.id, disposition: .alreadyProcessing)
        } catch {
            return IngestionReceipt(alertID: alert.id, disposition: .processingIncomplete)
        }
    }

    @discardableResult
    func processPending(limit: Int = 8, includeNeedsReview: Bool = false) async -> Int {
        await processPendingBatch(limit: limit, includeNeedsReview: includeNeedsReview).processed
    }

    /// Tombstones pre-existing empty or whitespace-only pending alerts so they do not
    /// remain stuck in `.pending` after upgrading or manual empty Shortcut invocations.
    @discardableResult
    func cleanUpEmptyPendingAlerts(now: Date = .now) -> Int {
        let pendingStatus = AlertStatus.pending.rawValue
        let descriptor = FetchDescriptor<InboxAlert>(
            predicate: #Predicate { alert in
                alert.statusRawValue == pendingStatus
            }
        )
        guard let pendingAlerts = try? context.fetch(descriptor) else { return 0 }
        var cleaned = 0
        for alert in pendingAlerts where Self.isEmptyBody(alert.rawBody) {
            alert.eraseSensitiveEvidence(now: now)
            alert.status = .rejected
            alert.rejectionCode = "tombstoned_excluded"
            alert.lastErrorCode = "prefilter_empty"
            cleaned += 1
        }
        if cleaned > 0 {
            try? save()
        }
        return cleaned
    }

    func processPendingBatch(
        limit: Int = 8,
        includeNeedsReview: Bool = false,
        shouldContinue: @MainActor () -> Bool = { true }
    ) async -> PendingProcessingSummary {
        _ = cleanUpEmptyPendingAlerts()
        guard limit > 0 else {
            return PendingProcessingSummary(
                processed: 0,
                imported: 0,
                needsReview: 0,
                rejected: 0,
                duplicates: 0,
                remaining: Self.pendingAlertCount(in: context),
                stoppedEarly: false
            )
        }
        let batchEpoch = Self.processingEpoch
        let pendingStatus = AlertStatus.pending.rawValue
        let processingStatus = AlertStatus.processing.rawValue
        let predicate: Predicate<InboxAlert>
        if includeNeedsReview {
            let importedStatus = AlertStatus.imported.rawValue
            let rejectedStatus = AlertStatus.rejected.rawValue
            let duplicateStatus = AlertStatus.duplicate.rawValue
            predicate = #Predicate { alert in
                alert.statusRawValue != importedStatus
                    && alert.statusRawValue != rejectedStatus
                    && alert.statusRawValue != duplicateStatus
                    && alert.rawBody != ""
            }
        } else {
            predicate = #Predicate { alert in
                (alert.statusRawValue == pendingStatus
                    || alert.statusRawValue == processingStatus)
                    && alert.rawBody != ""
            }
        }
        var descriptor = FetchDescriptor<InboxAlert>(
            predicate: predicate,
            sortBy: [SortDescriptor(\InboxAlert.createdAt)]
        )
        descriptor.fetchLimit = limit
        guard let alerts = try? context.fetch(descriptor) else {
            return PendingProcessingSummary(
                processed: 0,
                imported: 0,
                needsReview: 0,
                rejected: 0,
                duplicates: 0,
                remaining: Self.pendingAlertCount(in: context),
                stoppedEarly: false
            )
        }
        let eligibleAlertIDs = alerts.map(\.id)

        var processed = 0
        var imported = 0
        var needsReview = 0
        var rejected = 0
        var duplicates = 0
        var stoppedEarly = false
        let total = eligibleAlertIDs.count
        for (index, alertID) in eligibleAlertIDs.enumerated() {
            guard !Task.isCancelled, Self.processingEpoch == batchEpoch else {
                stoppedEarly = true
                break
            }
            guard shouldContinue() else {
                stoppedEarly = true
                break
            }
            guard let alert = try? findAlert(id: alertID) else { continue }
            let isOwnerRetry = includeNeedsReview && alert.status == .needsReview
            do {
                if let result = try await classifyAndProcessIfClaimed(
                    alert,
                    allowBeyondAutomaticAttemptLimit: includeNeedsReview,
                    expectedProcessingEpoch: batchEpoch,
                    isOwnerRetry: isOwnerRetry,
                    batchIndex: index + 1,
                    batchTotal: total
                ), result.didExecute {
                    switch result.receipt.disposition {
                    case .imported:
                        processed += 1
                        imported += 1
                    case .needsReview:
                        processed += 1
                        needsReview += 1
                    case .rejected:
                        processed += 1
                        rejected += 1
                    case .duplicate:
                        processed += 1
                        duplicates += 1
                    case .queued, .alreadyProcessing, .processingIncomplete, .ignoredEmpty, .ignoredSelf:
                        break
                    }
                }
            } catch {
                guard
                    Self.processingEpoch == batchEpoch,
                    let durableAlert = try? findAlert(id: alertID)
                else {
                    stoppedEarly = true
                    break
                }
                durableAlert.status = .pending
                durableAlert.lastErrorCode = "persistence_failed"
                durableAlert.updatedAt = .now
                try? save()
            }
        }
        return PendingProcessingSummary(
            processed: processed,
            imported: imported,
            needsReview: needsReview,
            rejected: rejected,
            duplicates: duplicates,
            remaining: Self.pendingAlertCount(in: context),
            stoppedEarly: stoppedEarly
        )
    }

    private func classifyAndProcessIfClaimed(
        _ alert: InboxAlert,
        allowBeyondAutomaticAttemptLimit: Bool,
        expectedProcessingEpoch: UInt64? = nil,
        retryParentOperationID: UUID? = nil,
        retryConfigurationMode: String = "current",
        isOwnerRetry: Bool = false,
        batchIndex: Int = 1,
        batchTotal: Int = 1
    ) async throws -> ProcessingAttemptResult? {
        let alertID = alert.id
        guard
            let preflightAlert = try findAlert(id: alertID),
            !Task.isCancelled,
            Self.canProcess(
                preflightAlert,
                allowNeedsReview: allowBeyondAutomaticAttemptLimit
            )
        else { return nil }
        let ownerStateAtEntry = try ownerState(for: preflightAlert)

        guard
            let currentAlert = try findAlert(id: alertID),
            !Task.isCancelled
        else { return nil }
        guard try ownerState(for: currentAlert) == ownerStateAtEntry else {
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(
                    alertID: alertID,
                    disposition: Self.currentDisposition(for: currentAlert)
                ),
                didExecute: false
            )
        }
        guard
            Self.canProcess(
                currentAlert,
                allowNeedsReview: allowBeyondAutomaticAttemptLimit
            )
        else { return nil }
        guard
            let claim = Self.acquireClaim(
                for: alertID,
                expectedProcessingEpoch: expectedProcessingEpoch
            )
        else { return nil }
        defer { Self.releaseClaim(for: alertID, claim: claim) }

        let prepared: PreparedProcessing
        do {
            prepared = try SmsProcessingStore.withAdmissionLock(container: context.container) {
                admissionContext in
                try prepareProcessing(
                    currentAlert,
                    admissionContext: admissionContext,
                    allowBeyondAutomaticAttemptLimit: allowBeyondAutomaticAttemptLimit,
                    retryParentOperationID: retryParentOperationID,
                    retryConfigurationMode: retryConfigurationMode,
                    isOwnerRetry: isOwnerRetry
                )
            }
        } catch SmsProcessingStoreError.admissionBusy {
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(alertID: alertID, disposition: .alreadyProcessing),
                didExecute: false
            )
        } catch SmsProcessingStoreError.sourceConflict {
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(alertID: alertID, disposition: .processingIncomplete),
                didExecute: false
            )
        }
        if case .receipt(let receipt, let sync) = prepared {
            if let sync, !context.hasChanges {
                applyCommittedSync(sync, to: currentAlert)
            }
            return ProcessingAttemptResult(receipt: receipt, didExecute: false)
        }

        let processingStore = SmsProcessingStore.shared(for: context.container)
        let sourceReference = AdmittedMessageRef(
            sourceID: currentAlert.id,
            admissionReceiptID: currentAlert.id,
            sourceDigest: CanonicalJSON.sha256(currentAlert.rawBody)
        )
        let outcome: SmsProcessingOutcome
        let committedAttemptCount: Int
        let committedAttemptAt: Date
        switch prepared {
        case .receipt(let receipt, let sync):
            if let sync, !context.hasChanges {
                applyCommittedSync(sync, to: currentAlert)
            }
            return ProcessingAttemptResult(receipt: receipt, didExecute: false)
        case .current(let snapshot, let initialClaim, let attemptCount, let attemptAt):
            committedAttemptCount = attemptCount
            committedAttemptAt = attemptAt
            liveObserver?.onStart(
                alertID,
                currentAlert.sender,
                currentAlert.rawBody,
                batchIndex,
                batchTotal
            )
            liveObserver?.onSourceMetadata?(
                alertID,
                currentAlert.sourceChannel,
                currentAlert.sourceApplication
            )
            defer { liveObserver?.onFinish(alertID) }
            let coordinator = SmsProcessingCoordinator(
                store: processingStore,
                extractor: smsExtractor,
                accountResolver: { evidence in
                    let lookupContext = ModelContext(self.context.container)
                    return try GroundedAccountResolver(context: lookupContext).resolve(evidence)
                },
                contextualAccountResolver: { reference, sourceEvidence in
                    let lookupContext = ModelContext(self.context.container)
                    return try GroundedAccountResolver(context: lookupContext).resolveOrCreate(
                        reference: reference,
                        sourceApplication: sourceEvidence.sourceApplication,
                        sender: sourceEvidence.sender,
                        rawBody: sourceEvidence.body,
                        allowsAutomaticAccountCreation: true,
                        allowsSourceAppAccountFallback: true
                    )
                }
            )
            let stageObserver = liveObserver?.makeStageObserver(alertID) ?? NoOpSmsProcessingObserver()
            outcome = await coordinator.process(
                source: sourceReference,
                operation: snapshot,
                observer: stageObserver,
                initialClaim: initialClaim
            )
        }
        guard Self.ownsClaim(for: alertID, claim: claim) else {
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(alertID: alertID, disposition: .processingIncomplete),
                didExecute: false
            )
        }
        currentAlert.attemptCount = committedAttemptCount
        currentAlert.lastAttemptAt = committedAttemptAt
        switch outcome {
        case .terminallyDiscarded(_, let reason):
            // The coordinator uses an independent model context. Mirror the erasure in
            // this context before saving the foreground status so stale source fields
            // can never be written back over the durable discard.
            currentAlert.eraseSensitiveEvidence()
            currentAlert.status = .rejected
            currentAlert.rejectionCode =
                reason == "extractor_none" ? "tombstoned_none" : "tombstoned_excluded"
            currentAlert.lastErrorCode = reason
            currentAlert.updatedAt = .now
            try save()
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(alertID: alertID, disposition: .rejected),
                didExecute: true
            )
        case .retainedForReview(_, _, let reasons):
            currentAlert.status = .needsReview
            currentAlert.lastErrorCode = reasons.first
            currentAlert.updatedAt = .now
            try save()
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(alertID: alertID, disposition: .needsReview),
                didExecute: true
            )
        case .persisted(_, let transactionIDs, _):
            currentAlert.status = .imported
            currentAlert.transactionID = transactionIDs.first ?? currentAlert.transactionID
            currentAlert.lastErrorCode = nil
            currentAlert.rejectionCode = nil
            currentAlert.parserName = SmsContractAssets.releaseID
            currentAlert.updatedAt = .now
            try save()
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(alertID: alertID, disposition: .imported),
                didExecute: true
            )
        case .retryableFailure(_, _, let reason), .stopped(_, _, let reason):
            currentAlert.status = .needsReview
            currentAlert.lastErrorCode = reason
            currentAlert.updatedAt = .now
            try save()
            return ProcessingAttemptResult(
                receipt: IngestionReceipt(alertID: alertID, disposition: .needsReview),
                didExecute: true
            )
        }
    }

    /// Ordinary queue recovery is not an extraction retry. Selection happens before
    /// reading current settings, and the initial durable lease is reserved before
    /// releasing the admission lock. No source identity is inferred from content.
    private func prepareProcessing(
        _ alert: InboxAlert,
        admissionContext: ModelContext,
        allowBeyondAutomaticAttemptLimit: Bool,
        retryParentOperationID: UUID?,
        retryConfigurationMode: String,
        isOwnerRetry: Bool
    ) throws -> PreparedProcessing {
        let sourceID = alert.id
        guard
            let durableAlert = try admissionContext.fetch(
                FetchDescriptor<InboxAlert>(predicate: #Predicate { $0.id == sourceID })
            ).first
        else { throw SmsProcessingStoreError.sourceNotFound }
        // A stale context must not process or write back evidence replaced elsewhere.
        guard
            durableAlert.rawBody.utf8.elementsEqual(alert.rawBody.utf8),
            durableAlert.sender.utf8.elementsEqual(alert.sender.utf8),
            durableAlert.receivedAt == alert.receivedAt,
            durableAlert.sourceIdentity == alert.sourceIdentity,
            durableAlert.sourceApplication == alert.sourceApplication
        else { throw SmsProcessingStoreError.sourceConflict }
        if [.imported, .rejected, .duplicate].contains(durableAlert.status) {
            return .receipt(
                IngestionReceipt(
                    alertID: sourceID,
                    disposition: Self.currentDisposition(for: durableAlert)
                ),
                nil
            )
        }

        let operations = try admissionContext.fetch(
            FetchDescriptor<SmsProcessingOperation>(
                predicate: #Predicate { $0.sourceAlertID == sourceID },
                sortBy: [SortDescriptor(\SmsProcessingOperation.createdAt, order: .reverse)]
            )
        ).sorted {
            if $0.createdAt == $1.createdAt { return $0.id.uuidString > $1.id.uuidString }
            return $0.createdAt > $1.createdAt
        }
        let now = Date.now
        if operations.contains(where: {
            $0.settledAt == nil && $0.ownerToken != nil
                && $0.claimExpiresAt.map { $0 > now } == true
        }) {
            return .receipt(
                IngestionReceipt(alertID: sourceID, disposition: .alreadyProcessing),
                nil
            )
        }
        let latest = operations.first
        if let latest {
            switch latest.state {
            case .persisted:
                durableAlert.status = .imported
                durableAlert.lastErrorCode = nil
                durableAlert.updatedAt = now
                try saveAdmission(admissionContext)
                return .receipt(
                    IngestionReceipt(alertID: sourceID, disposition: .imported),
                    CommittedAlertSync(
                        status: .imported,
                        lastErrorCode: nil,
                        rejectionCode: durableAlert.rejectionCode,
                        updatedAt: now,
                        erasedEvidence: false
                    )
                )
            case .discarded:
                durableAlert.eraseSensitiveEvidence(now: now)
                durableAlert.status = .rejected
                durableAlert.rejectionCode = latest.retentionState
                durableAlert.lastErrorCode = latest.tombstoneReason
                try saveAdmission(admissionContext)
                return .receipt(
                    IngestionReceipt(alertID: sourceID, disposition: .rejected),
                    CommittedAlertSync(
                        status: .rejected,
                        lastErrorCode: latest.tombstoneReason,
                        rejectionCode: latest.retentionState,
                        updatedAt: now,
                        erasedEvidence: true
                    )
                )
            default:
                break
            }
        }
        if let latest, !isOwnerRetry {
            switch latest.state {
            case .retainedReview:
                durableAlert.status = .needsReview
                let operationID = latest.id
                let review = try admissionContext.fetch(
                    FetchDescriptor<SmsReviewCase>(
                        predicate: #Predicate { $0.currentOperationID == operationID }
                    )
                ).first
                let errorCode = review?.reasonCodesRawValue
                    .split(separator: "\n").first.map(String.init)
                durableAlert.lastErrorCode = errorCode
                durableAlert.updatedAt = now
                try saveAdmission(admissionContext)
                return .receipt(
                    IngestionReceipt(alertID: sourceID, disposition: .needsReview),
                    CommittedAlertSync(
                        status: .needsReview,
                        lastErrorCode: errorCode,
                        rejectionCode: durableAlert.rejectionCode,
                        updatedAt: now,
                        erasedEvidence: false
                    )
                )
            default:
                // Frozen decoding/executable-adapter restoration is not yet supported.
                // Keep the original operation intact and make the owner retry explicit.
                return try requireOperationRecovery(
                    durableAlert,
                    admissionContext: admissionContext,
                    now: now
                )
            }
        }
        if isOwnerRetry, let latest {
            if let retryParentOperationID, retryParentOperationID != latest.id {
                throw SmsProcessingStoreError.stateConflict
            }
            // Expired/malformed leases must pass through the existing recovery fence;
            // a retry cannot make still-unsettled model work its own parent implicitly.
            if latest.settledAt == nil {
                guard latest.ownerToken == nil,
                    [.ready, .interrupted, .retryWait].contains(latest.state)
                else {
                    return try requireOperationRecovery(
                        durableAlert,
                        admissionContext: admissionContext,
                        now: now
                    )
                }
            }
        } else if retryParentOperationID != nil {
            throw SmsProcessingStoreError.operationNotFound
        }
        let parentID = isOwnerRetry ? latest?.id : nil

        if !allowBeyondAutomaticAttemptLimit,
            durableAlert.attemptCount >= Self.automaticAttemptLimit
        {
            durableAlert.status = .needsReview
            durableAlert.lastErrorCode = "automatic_retry_limit_reached"
            durableAlert.updatedAt = now
            try saveAdmission(admissionContext)
            return .receipt(
                IngestionReceipt(alertID: sourceID, disposition: .needsReview),
                CommittedAlertSync(
                    status: .needsReview,
                    lastErrorCode: "automatic_retry_limit_reached",
                    rejectionCode: durableAlert.rejectionCode,
                    updatedAt: now,
                    erasedEvidence: false
                )
            )
        }
        guard let currency = PrimaryCurrencySettings.confirmedCode else {
            durableAlert.status = .pending
            durableAlert.lastErrorCode = "configuration_primary_currency_required"
            durableAlert.updatedAt = now
            try saveAdmission(admissionContext)
            return .receipt(
                IngestionReceipt(alertID: sourceID, disposition: .queued),
                CommittedAlertSync(
                    status: .pending,
                    lastErrorCode: "configuration_primary_currency_required",
                    rejectionCode: durableAlert.rejectionCode,
                    updatedAt: now,
                    erasedEvidence: false
                )
            )
        }
        let settings = try retryConfiguration(
            parentOperationID: parentID,
            mode: retryConfigurationMode,
            currentPrimaryCurrency: currency,
            context: admissionContext
        )
        let originalContract = try originalConfigurationContract(
            parentOperationID: parentID,
            mode: retryConfigurationMode,
            context: admissionContext
        )
        if let originalContract, originalContract != SmsContractAssets.releaseID {
            durableAlert.status = .needsReview
            durableAlert.lastErrorCode = "original_configuration_adapter_unavailable"
            durableAlert.updatedAt = now
            try saveAdmission(admissionContext)
            return .receipt(
                IngestionReceipt(alertID: sourceID, disposition: .needsReview),
                CommittedAlertSync(
                    status: .needsReview,
                    lastErrorCode: "original_configuration_adapter_unavailable",
                    rejectionCode: durableAlert.rejectionCode,
                    updatedAt: now,
                    erasedEvidence: false
                )
            )
        }
        let nextAttemptCount = durableAlert.attemptCount + 1
        durableAlert.status = .processing
        durableAlert.attemptCount = nextAttemptCount
        durableAlert.lastAttemptAt = now
        durableAlert.updatedAt = now
        try saveAdmission(admissionContext)
        let trigger =
            isOwnerRetry
            ? "retry" : (allowBeyondAutomaticAttemptLimit ? "foreground_or_user" : "automatic_recovery")
        let snapshot = try SmsOperationSnapshotFactory(context: admissionContext).create(
            sourceAlertID: sourceID,
            parentOperationID: parentID,
            trigger: trigger,
            primaryCurrency: settings.primaryCurrency,
            enabledProfiles: settings.enabledProfiles,
            strictSpanCoordinates: settings.strictSpanCoordinates,
            extractorEligibilityOverride: extractorEligibilityOverride
        )
        let claim = try SmsProcessingStore.claimForAdmission(
            operationID: snapshot.operationID,
            context: admissionContext
        )
        return .current(snapshot, claim, nextAttemptCount, now)
    }

    private func requireOperationRecovery(
        _ alert: InboxAlert,
        admissionContext: ModelContext,
        now: Date
    ) throws -> PreparedProcessing {
        alert.status = .needsReview
        alert.lastErrorCode = "saved_operation_requires_explicit_retry"
        alert.updatedAt = now
        try saveAdmission(admissionContext)
        return .receipt(
            IngestionReceipt(alertID: alert.id, disposition: .processingIncomplete),
            CommittedAlertSync(
                status: .needsReview,
                lastErrorCode: "saved_operation_requires_explicit_retry",
                rejectionCode: alert.rejectionCode,
                updatedAt: now,
                erasedEvidence: false
            )
        )
    }

    private func applyCommittedSync(_ sync: CommittedAlertSync, to alert: InboxAlert) {
        if sync.erasedEvidence {
            alert.eraseSensitiveEvidence(now: sync.updatedAt)
        }
        alert.status = sync.status
        alert.lastErrorCode = sync.lastErrorCode
        alert.rejectionCode = sync.rejectionCode
        alert.updatedAt = sync.updatedAt
        try? context.save()
    }

    private func retryConfiguration(
        parentOperationID: UUID?,
        mode: String,
        currentPrimaryCurrency: String,
        context lookupContext: ModelContext
    ) throws -> (primaryCurrency: String, enabledProfiles: [String], strictSpanCoordinates: Bool) {
        let currentStrictSpanCoordinates = ExtractionValidationSettings.isStrictSpanCoordinatesEnabled()
        guard mode == "original", let parentOperationID else {
            return (
                currentPrimaryCurrency,
                currentPrimaryCurrency == "INR" ? ["core-en", "india"] : ["core-en"],
                currentStrictSpanCoordinates
            )
        }
        let parentID = parentOperationID
        guard
            let operation = try lookupContext.fetch(
                FetchDescriptor<SmsProcessingOperation>(
                    predicate: #Predicate { $0.id == parentID }
                )
            ).first,
            let document = try? JSONSerialization.jsonObject(
                with: Data(operation.configurationJSON.utf8)
            ) as? [String: Any],
            let currencyContext = document["currency_context"] as? [String: Any],
            let primaryCurrency = currencyContext["primary_currency"] as? String,
            CurrencyFormatter.supportedScales[primaryCurrency] != nil,
            let enabledProfiles = currencyContext["enabled_profile_ids"] as? [String],
            !enabledProfiles.isEmpty,
            enabledProfiles.allSatisfy({ ["core-en", "india"].contains($0) })
        else { throw AlertIngestionError.persistenceFailed }
        let extractor = document["extractor"] as? [String: Any]
        let strictSpanCoordinates: Bool
        if let rawStrict = extractor?["strict_span_coordinates"] {
            guard let number = rawStrict as? NSNumber,
                CFGetTypeID(number) == CFBooleanGetTypeID()
            else { throw AlertIngestionError.persistenceFailed }
            strictSpanCoordinates = number.boolValue
        } else {
            strictSpanCoordinates = true
        }
        return (primaryCurrency, enabledProfiles, strictSpanCoordinates)
    }

    private func originalConfigurationContract(
        parentOperationID: UUID?,
        mode: String,
        context lookupContext: ModelContext
    ) throws -> String? {
        guard mode == "original", let parentOperationID else { return nil }
        let parentID = parentOperationID
        guard
            let operation = try lookupContext.fetch(
                FetchDescriptor<SmsProcessingOperation>(
                    predicate: #Predicate { $0.id == parentID }
                )
            ).first,
            let document = try? JSONSerialization.jsonObject(
                with: Data(operation.configurationJSON.utf8)
            ) as? [String: Any],
            let contract = document["contract"] as? String
        else { throw AlertIngestionError.persistenceFailed }
        return contract
    }

    private func findAlert(sourceIdentity: String) throws -> InboxAlert? {
        let targetIdentity = sourceIdentity
        var descriptor = FetchDescriptor<InboxAlert>(
            predicate: #Predicate { alert in
                alert.sourceIdentity == targetIdentity
            }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func findAlert(id: UUID) throws -> InboxAlert? {
        let targetID = id
        var descriptor = FetchDescriptor<InboxAlert>(
            predicate: #Predicate { alert in
                alert.id == targetID
            }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func canProcess(
        _ alert: InboxAlert,
        allowNeedsReview: Bool
    ) -> Bool {
        switch alert.status {
        case .pending, .processing:
            true
        case .needsReview:
            allowNeedsReview
        case .imported, .rejected, .duplicate:
            false
        }
    }

    private static func currentDisposition(for alert: InboxAlert) -> IngestionDisposition {
        switch alert.status {
        case .pending, .processing:
            .queued
        case .imported:
            .imported
        case .needsReview:
            .needsReview
        case .rejected:
            .rejected
        case .duplicate:
            .duplicate
        }
    }

    private func ownerState(for alert: InboxAlert) throws -> OwnerState {
        let transaction = try findTransaction(for: alert)
        return OwnerState(
            alertUpdatedAt: alert.updatedAt,
            transactionID: alert.transactionID,
            transactionUpdatedAt: transaction?.updatedAt,
            transactionWasEdited: transaction?.isEdited
        )
    }

    private func findTransaction(for alert: InboxAlert) throws -> Transaction? {
        guard let transactionID = alert.transactionID else { return nil }
        return try findTransaction(id: transactionID)
    }

    private func findTransaction(id: UUID) throws -> Transaction? {
        try context.fetch(FetchDescriptor<Transaction>()).first { $0.id == id }
    }

    private func save() throws {
        do {
            try contextSaver(context)
        } catch {
            context.rollback()
            throw AlertIngestionError.persistenceFailed
        }
    }

    private func saveAdmission(_ admissionContext: ModelContext) throws {
        do {
            try contextSaver(admissionContext)
        } catch {
            admissionContext.rollback()
            throw AlertIngestionError.persistenceFailed
        }
    }

    private static func acquireClaim(
        for alertID: UUID,
        expectedProcessingEpoch: UInt64?
    ) -> ProcessingClaim? {
        guard
            expectedProcessingEpoch == nil || expectedProcessingEpoch == processingEpoch,
            processingClaims[alertID] == nil
        else { return nil }
        let claim = ProcessingClaim(token: UUID(), epoch: processingEpoch)
        processingClaims[alertID] = claim
        return claim
    }

    private static func ownsClaim(for alertID: UUID, claim: ProcessingClaim) -> Bool {
        claim.epoch == processingEpoch && processingClaims[alertID] == claim
    }

    private static func releaseClaim(for alertID: UUID, claim: ProcessingClaim) {
        guard ownsClaim(for: alertID, claim: claim) else { return }
        processingClaims[alertID] = nil
    }

    static func invalidateAllProcessingClaims() {
        processingEpoch &+= 1
        processingClaims.removeAll()
    }
}
