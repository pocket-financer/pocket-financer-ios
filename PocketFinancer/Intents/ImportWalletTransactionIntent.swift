import AppIntents
import Foundation
import SwiftData
import WidgetKit

struct ImportWalletTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Import Wallet Transaction"
    static let description = IntentDescription(
        "Saves an Apple Wallet or Apple Pay transaction locally without waiting for an AI model."
    )
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Amount")
    var amountText: String

    @Parameter(title: "Counterparty / Merchant")
    var counterparty: String?

    @Parameter(title: "Card or Pass")
    var cardOrPassName: String?

    @Parameter(title: "Currency")
    var currencyCode: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Import wallet transaction of \(\.$amountText)") {
            \.$counterparty
            \.$cardOrPassName
            \.$currencyCode
        }
    }

    init() {}

    init(
        amountText: String,
        counterparty: String? = nil,
        cardOrPassName: String? = nil,
        currencyCode: String? = nil
    ) {
        self.amountText = amountText
        self.counterparty = counterparty
        self.cardOrPassName = cardOrPassName
        self.currencyCode = currencyCode
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let receipt = try await Self.execute(
            amountText: amountText,
            counterparty: counterparty,
            cardOrPassName: cardOrPassName,
            currencyCode: currencyCode
        )
        return .result(
            value: receipt.disposition.rawValue,
            dialog: IntentDialog(stringLiteral: receipt.safeDialog)
        )
    }

    @MainActor
    static func execute(
        amountText: String,
        counterparty: String?,
        cardOrPassName: String?,
        currencyCode: String?,
        receivedAt: Date = .now,
        defaults: UserDefaults = .standard,
        openDatabase: @MainActor () async throws -> AppDatabase = {
            try await AppDatabase.openShared()
        },
        notificationClient: any DailySyncNotificationCenterClient = LiveUserNotificationCenterClient(),
        reloadWidgets: @MainActor () -> Void = {
            WidgetCenter.shared.reloadAllTimelines()
        }
    ) async throws -> IngestionReceipt {
        let trimmedAmount = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAmount.isEmpty else {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredEmpty)
        }

        let fallbackCurrency = PrimaryCurrencySettings.snapshot(in: defaults).currentCode
        guard
            let parsedMoney = CurrencyProfileRegistry.parseGlobalMoney(
                text: trimmedAmount,
                explicitCurrencyCode: currencyCode,
                fallbackCurrency: fallbackCurrency,
                provenance: "apple_wallet_intent"
            ),
            parsedMoney.minorUnits > 0
        else {
            return IngestionReceipt(alertID: UUID(), disposition: .ignoredEmpty)
        }

        let database: AppDatabase
        do {
            database = try await openDatabase()
            try database.refreshFileProtection()
        } catch {
            throw ImportTransactionAlertIntentError.localStoreUnavailable
        }

        let trimmedCounterparty = counterparty?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedCard = cardOrPassName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sourceIdentity = AlertSourceIdentity.fingerprint(
            sender: trimmedCard.isEmpty ? "Apple Wallet" : trimmedCard,
            body: "\(parsedMoney.currency):\(parsedMoney.minorUnits):\(trimmedCounterparty):\(trimmedCard)",
            receivedAt: receivedAt,
            sourceApplication: "Apple Wallet"
        )
        let amountDisplayText = CurrencyFormatter.string(
            minorUnits: parsedMoney.minorUnits,
            currencyCode: parsedMoney.currency
        )

        let receipt: IngestionReceipt
        do {
            receipt = try await SmsProcessingStore.shared(for: database.container)
                .persistWalletTransaction(
                    sourceIdentity: sourceIdentity,
                    amountMinorUnits: parsedMoney.minorUnits,
                    currencyCode: parsedMoney.currency,
                    amountDisplayText: amountDisplayText,
                    counterparty: trimmedCounterparty.isEmpty ? nil : trimmedCounterparty,
                    cardOrPassName: trimmedCard.isEmpty ? nil : trimmedCard,
                    receivedAt: receivedAt
                )
        } catch {
            throw ImportTransactionAlertIntentError.notSaved
        }

        let settings = AlertProcessingSettings.snapshot(in: defaults)
        let completedOnboarding = defaults.bool(forKey: AppPreferenceKey.completedOnboarding)
        let isCurrencyConfirmed = PrimaryCurrencySettings.snapshot(in: defaults).isConfirmed
        if settings.mode == .instant && completedOnboarding && isCurrencyConfirmed {
            await DailySyncNotificationManager.postInstantOutcomeNotification(
                for: receipt.disposition,
                client: notificationClient
            )
        }
        reloadWidgets()
        return receipt
    }
}
