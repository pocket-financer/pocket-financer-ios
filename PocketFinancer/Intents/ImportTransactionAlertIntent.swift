import AppIntents
import Foundation
import SwiftData

enum ImportTransactionAlertIntentError: Error, LocalizedError, Sendable {
    case localStoreUnavailable
    case notSaved

    var errorDescription: String? {
        switch self {
        case .localStoreUnavailable:
            "Pocket Financer could not access its protected local store. This alert was not saved. Open Pocket Financer, retry local storage, then run this action again."
        case .notSaved:
            "Pocket Financer could not commit this alert to local storage. This alert was not saved. Open Pocket Financer, then run this action again."
        }
    }
}

struct ImportTransactionAlertIntent: AppIntent {
    static let title: LocalizedStringResource = "Import Transaction Alert"
    static let description = IntentDescription(
        "Saves a transaction alert locally for Pocket Financer to process later on this iPhone."
    )
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(
        title: "Message Body",
        description: "The complete text of the incoming alert",
        inputOptions: .init(multiline: true),
        inputConnectionBehavior: .connectToPreviousIntentResult
    )
    var body: String

    @Parameter(title: "Notification Title")
    var title: String?

    @Parameter(title: "Notification Subtitle")
    var subtitle: String?

    @Parameter(title: "Sender")
    var sender: String?

    @Parameter(title: "Received At")
    var receivedAt: Date?

    @Parameter(title: "Source Application")
    var sourceApplication: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Import transaction alert from \(\.$body)") {
            \.$title
            \.$subtitle
            \.$sender
            \.$receivedAt
            \.$sourceApplication
        }
    }

    init() {}

    init(
        body: String,
        title: String? = nil,
        subtitle: String? = nil,
        sender: String? = nil,
        receivedAt: Date? = nil,
        sourceApplication: String? = nil
    ) {
        self.body = body
        self.title = title
        self.subtitle = subtitle
        self.sender = sender
        self.receivedAt = receivedAt
        self.sourceApplication = sourceApplication
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let receipt = try await Self.execute(
            body: body,
            title: title,
            subtitle: subtitle,
            sender: sender,
            receivedAt: receivedAt,
            sourceApplication: sourceApplication
        )
        return .result(
            value: receipt.disposition.rawValue,
            dialog: IntentDialog(stringLiteral: receipt.safeDialog)
        )
    }

    @MainActor
    static func execute(
        body: String,
        title: String? = nil,
        subtitle: String? = nil,
        sender: String?,
        receivedAt: Date?,
        sourceApplication: String?,
        defaults: UserDefaults = .standard,
        smsExtractor: any AlertExtracting = FoundationSmsExtractor(),
        extractorEligibilityOverride: Bool? = nil,
        openDatabase: @MainActor () async throws -> AppDatabase = {
            try await AppDatabase.openShared()
        },
        notificationClient: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient()
    ) async throws -> IngestionReceipt {
        if AlertSourceIdentity.isSelfNotification(sourceApplication: sourceApplication) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredSelf)
        }
        if AlertIngestionService.isEmptyBody(body) {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredEmpty)
        }
        let settings = AlertProcessingSettings.snapshot(in: defaults)
        let completedOnboarding = defaults.bool(forKey: AppPreferenceKey.completedOnboarding)
        let isCurrencyConfirmed = PrimaryCurrencySettings.snapshot(in: defaults).isConfirmed

        do {
            switch settings.mode {
            case .instant where completedOnboarding && isCurrencyConfirmed:
                let receipt = try await AlertIngestionService.ingestLive(
                    body: body,
                    title: title,
                    subtitle: subtitle,
                    sender: sender,
                    receivedAt: receivedAt,
                    sourceApplication: sourceApplication,
                    origin: .shortcut,
                    smsExtractor: smsExtractor,
                    extractorEligibilityOverride: extractorEligibilityOverride,
                    openDatabase: openDatabase
                )
                await DailySyncNotificationManager.postInstantOutcomeNotification(
                    for: receipt.disposition,
                    client: notificationClient
                )
                return receipt

            case .dailyPrompt:
                let database: AppDatabase
                do {
                    database = try await openDatabase()
                    try database.refreshFileProtection()
                } catch {
                    throw AlertIngestionError.storeUnavailable
                }
                let context = database.container.mainContext
                let service = AlertIngestionService(context: context)
                let receipt = try service.enqueue(
                    body: body,
                    title: title,
                    subtitle: subtitle,
                    sender: sender,
                    receivedAt: receivedAt,
                    sourceApplication: sourceApplication,
                    origin: .shortcut,
                    discardPrefilterExcluded: true
                )
                let pendingCount = AlertIngestionService.pendingAlertCount(in: context)
                await DailySyncNotificationManager.refreshDailySchedule(
                    pendingCount: pendingCount,
                    defaults: defaults,
                    client: notificationClient
                )
                return receipt

            case .manual, .instant:
                return try await AlertIngestionService.enqueueLive(
                    body: body,
                    title: title,
                    subtitle: subtitle,
                    sender: sender,
                    receivedAt: receivedAt,
                    sourceApplication: sourceApplication,
                    origin: .shortcut,
                    discardPrefilterExcluded: true,
                    openDatabase: openDatabase
                )
            }
        } catch AlertIngestionError.storeUnavailable {
            throw ImportTransactionAlertIntentError.localStoreUnavailable
        } catch {
            throw ImportTransactionAlertIntentError.notSaved
        }
    }
}
