import Foundation
import Observation

nonisolated enum LiveEngineStage: Int, CaseIterable, Equatable, Sendable {
    case prefilter = 0
    case localContext = 1
    case groundedSelection = 2
    case encryptedPersistence = 3

    var title: String {
        switch self {
        case .prefilter:
            "1 · Deterministic Prefilter"
        case .localContext:
            "2 · Local Prompt & Context"
        case .groundedSelection:
            "3 · Grounded Selection"
        case .encryptedPersistence:
            "4 · Encrypted Persistence"
        }
    }

    var description: String {
        switch self {
        case .prefilter:
            "Structural & signal body check"
        case .localContext:
            "Apple Foundation Models session"
        case .groundedSelection:
            "Structured output & verbatim verification"
        case .encryptedPersistence:
            "SwiftData atomic commit & scrub"
        }
    }

    var shortLabel: String {
        switch self {
        case .prefilter:
            "Prefilter"
        case .localContext:
            "Model Context"
        case .groundedSelection:
            "Grounded Check"
        case .encryptedPersistence:
            "Saving"
        }
    }

    static func stage(forTraceStage traceStage: String, status: String) -> LiveEngineStage {
        switch traceStage {
        case "claim", "prefilter", "analysis":
            return .prefilter
        case "triage":
            return .localContext
        case "selector_execution":
            return status == "running" ? .localContext : .groundedSelection
        case "selector_validation", "reconstruction", "account_resolution":
            return .groundedSelection
        case "persistence_gate", "settlement":
            return .encryptedPersistence
        default:
            return .prefilter
        }
    }
}

nonisolated struct LiveEngineActiveAlert: Equatable, Sendable {
    let alertID: UUID
    let sender: String
    let body: String
    let alertIndex: Int
    let alertTotal: Int
    let stage: LiveEngineStage
    let sourceChannel: AlertSourceChannel
    let sourceApplication: String?

    init(
        alertID: UUID,
        sender: String,
        body: String,
        alertIndex: Int,
        alertTotal: Int,
        stage: LiveEngineStage,
        sourceChannel: AlertSourceChannel = .sms,
        sourceApplication: String? = nil
    ) {
        self.alertID = alertID
        self.sender = sender
        self.body = body
        self.alertIndex = alertIndex
        self.alertTotal = alertTotal
        self.stage = stage
        self.sourceChannel = sourceChannel
        self.sourceApplication = sourceApplication
    }

    var trimmedSender: String {
        sender.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var provenanceLabel: String {
        let app = sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !app.isEmpty && app.lowercased() != "messages" && app.lowercased() != "sms" {
            return "\(sourceChannel.displayName) · \(app)"
        }
        if !trimmedSender.isEmpty {
            return "\(sourceChannel.displayName) · \(trimmedSender)"
        }
        return sourceChannel.displayName
    }

    var stageSummary: String {
        "\(alertIndex)/\(alertTotal) · \(stage.shortLabel)"
    }
}

nonisolated enum LiveEngineDeduplicator {
    static func queuedAlertIDs(
        _ candidates: [(id: UUID, status: AlertStatus)],
        activeAlertID: UUID?
    ) -> [UUID] {
        candidates
            .filter { ($0.status == .pending || $0.status == .processing) && $0.id != activeAlertID }
            .map(\.id)
    }

    static func deduplicatedQueuedAlerts(
        _ alerts: [InboxAlert],
        activeAlertID: UUID?
    ) -> [InboxAlert] {
        alerts.filter { alert in
            (alert.status == .pending || alert.status == .processing) && alert.id != activeAlertID
        }
    }

    static func reviewBadgeCount(
        reviewTransactionIDs: Set<UUID>,
        alerts: [(status: AlertStatus, transactionID: UUID?)]
    ) -> Int {
        let unrepresentedAlertCount = alerts.count { alert in
            guard alert.status == .needsReview else { return false }
            if let transactionID = alert.transactionID, reviewTransactionIDs.contains(transactionID) {
                return false
            }
            return true
        }
        return reviewTransactionIDs.count + unrepresentedAlertCount
    }
}

private nonisolated struct LiveEngineStageObserver: SmsProcessingObserver {
    private let onEvent: @MainActor @Sendable (SmsProcessingObserverEvent) -> Void

    init(onEvent: @escaping @MainActor @Sendable (SmsProcessingObserverEvent) -> Void) {
        self.onEvent = onEvent
    }

    func didReceive(_ event: SmsProcessingObserverEvent) async {
        onEvent(event)
    }
}

@Observable
@MainActor
final class LiveEngineCoordinator {
    private(set) var activeAlert: LiveEngineActiveAlert?
    private(set) var isStopping = false
    var isInspectorPresented = false

    private var activeSessionToken: UUID?
    private var activeTask: Task<Void, Never>?

    var isActive: Bool { activeAlert != nil }

    func beginSession() -> UUID {
        activeTask?.cancel()
        activeTask = nil
        activeAlert = nil
        let token = UUID()
        activeSessionToken = token
        isStopping = false
        return token
    }

    func registerTask(_ task: Task<Void, Never>, for sessionToken: UUID) {
        guard activeSessionToken == sessionToken else { return }
        activeTask = task
    }

    func beginAlert(
        id: UUID,
        sender: String,
        body: String,
        index: Int,
        total: Int,
        sourceChannel: AlertSourceChannel = .sms,
        sourceApplication: String? = nil,
        sessionToken: UUID? = nil
    ) {
        if let sessionToken, activeSessionToken != sessionToken {
            return
        }
        activeAlert = LiveEngineActiveAlert(
            alertID: id,
            sender: sender,
            body: body,
            alertIndex: max(index, 1),
            alertTotal: max(total, max(index, 1)),
            stage: .prefilter,
            sourceChannel: sourceChannel,
            sourceApplication: sourceApplication
        )
    }

    func updateSourceMetadata(
        for alertID: UUID,
        sourceChannel: AlertSourceChannel,
        sourceApplication: String?,
        sessionToken: UUID? = nil
    ) {
        if let sessionToken, activeSessionToken != sessionToken {
            return
        }
        guard let current = activeAlert, current.alertID == alertID else { return }
        activeAlert = LiveEngineActiveAlert(
            alertID: current.alertID,
            sender: current.sender,
            body: current.body,
            alertIndex: current.alertIndex,
            alertTotal: current.alertTotal,
            stage: current.stage,
            sourceChannel: sourceChannel,
            sourceApplication: sourceApplication
        )
    }

    func handleTraceEvent(
        _ event: SmsProcessingObserverEvent,
        for alertID: UUID,
        sessionToken: UUID? = nil
    ) {
        let stage = LiveEngineStage.stage(forTraceStage: event.stage, status: event.status)
        advanceStage(stage, for: alertID, sessionToken: sessionToken)
    }

    func advanceStage(
        _ stage: LiveEngineStage,
        for alertID: UUID,
        sessionToken: UUID? = nil
    ) {
        if let sessionToken, activeSessionToken != sessionToken {
            return
        }
        guard let current = activeAlert, current.alertID == alertID else { return }
        let nextStage = stage.rawValue >= current.stage.rawValue ? stage : current.stage
        activeAlert = LiveEngineActiveAlert(
            alertID: current.alertID,
            sender: current.sender,
            body: current.body,
            alertIndex: current.alertIndex,
            alertTotal: current.alertTotal,
            stage: nextStage,
            sourceChannel: current.sourceChannel,
            sourceApplication: current.sourceApplication
        )
    }

    func finishAlert(id: UUID, sessionToken: UUID? = nil) {
        if let sessionToken, activeSessionToken != sessionToken {
            return
        }
        if activeAlert?.alertID == id {
            activeAlert = nil
        }
    }

    func finishSession(_ sessionToken: UUID) {
        guard activeSessionToken == sessionToken else { return }
        activeSessionToken = nil
        activeTask = nil
        activeAlert = nil
        isStopping = false
    }

    func resetToIdle() {
        activeTask?.cancel()
        activeSessionToken = nil
        activeTask = nil
        activeAlert = nil
        isStopping = false
        isInspectorPresented = false
    }

    func presentInspector() {
        isInspectorPresented = true
    }

    func dismissInspector() {
        isInspectorPresented = false
    }

    func stopActiveProcessing() {
        guard activeAlert != nil || activeTask != nil else { return }
        isStopping = true
        activeTask?.cancel()
    }

    func makeObserver(for alertID: UUID, sessionToken: UUID? = nil) -> any SmsProcessingObserver {
        LiveEngineStageObserver { [weak self] event in
            self?.handleTraceEvent(event, for: alertID, sessionToken: sessionToken)
        }
    }

    func makeIngestionObserver(sessionToken: UUID? = nil) -> AlertIngestionLiveObserver {
        AlertIngestionLiveObserver(
            onStart: { [weak self] alertID, sender, body, index, total in
                self?.beginAlert(
                    id: alertID,
                    sender: sender,
                    body: body,
                    index: index,
                    total: total,
                    sessionToken: sessionToken
                )
            },
            onFinish: { [weak self] alertID in
                self?.finishAlert(id: alertID, sessionToken: sessionToken)
            },
            makeStageObserver: { [weak self] alertID in
                self?.makeObserver(for: alertID, sessionToken: sessionToken)
                    ?? NoOpSmsProcessingObserver()
            },
            onSourceMetadata: { [weak self] alertID, channel, sourceApp in
                self?.updateSourceMetadata(
                    for: alertID,
                    sourceChannel: channel,
                    sourceApplication: sourceApp,
                    sessionToken: sessionToken
                )
            }
        )
    }
}
