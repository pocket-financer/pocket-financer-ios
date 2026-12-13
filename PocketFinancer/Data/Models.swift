import Foundation
import SwiftData

enum AlertStatus: String, CaseIterable, Sendable {
    case pending
    case processing
    case imported
    case needsReview
    case rejected
    case duplicate
}

enum AlertOrigin: String, CaseIterable, Sendable {
    case shortcut
    case manual
}

enum TransactionDirection: String, CaseIterable, Identifiable, Sendable {
    case debit
    case credit

    var id: String { rawValue }
}

enum ReviewState: String, CaseIterable, Sendable {
    case confirmed
    case needsReview
}

enum AccountKind: String, CaseIterable, Identifiable, Sendable {
    case account
    case card
    case unknown

    var id: String { rawValue }
}

nonisolated enum AlertSourceChannel: String, CaseIterable, Codable, Identifiable, Sendable {
    case sms
    case appNotification = "app_notification"
    case emailNotification = "email_notification"
    case walletTap = "wallet_tap"
    case manual

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sms:
            "SMS"
        case .appNotification:
            "App Notification"
        case .emailNotification:
            "Email"
        case .walletTap:
            "Wallet Tap"
        case .manual:
            "Manual"
        }
    }

    var systemImage: String {
        switch self {
        case .sms:
            "message"
        case .appNotification:
            "bell.badge"
        case .emailNotification:
            "envelope"
        case .walletTap:
            "creditcard.and.123"
        case .manual:
            "square.and.pencil"
        }
    }

    var isExternalNotificationOrSms: Bool {
        self == .sms || self == .appNotification || self == .emailNotification
    }
}

nonisolated enum AccountResolutionKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case bankAccount = "bank_account"
    case card
    case vpa
    case walletPass = "wallet_pass"
    case paymentApp = "payment_app"

    var id: String { rawValue }

    var precedenceRank: Int {
        switch self {
        case .bankAccount, .card:
            4
        case .vpa:
            3
        case .walletPass:
            2
        case .paymentApp:
            1
        }
    }

    var displayName: String {
        switch self {
        case .bankAccount:
            "Bank Account"
        case .card:
            "Card"
        case .vpa:
            "UPI / VPA"
        case .walletPass:
            "Wallet Pass"
        case .paymentApp:
            "Payment App"
        }
    }

    var legacyKind: AccountKind {
        switch self {
        case .card, .walletPass:
            .card
        case .bankAccount, .vpa, .paymentApp:
            .account
        }
    }
}

@Model
final class InboxAlert {
    @Attribute(.unique) var id: UUID
    var sourceIdentity: String
    var contentDigest: String
    var originRawValue: String
    var sourceApplication: String?
    var normalizedSender: String
    var sender: String
    var rawBody: String
    var receivedAt: Date
    var createdAt: Date
    var updatedAt: Date
    var statusRawValue: String
    var attemptCount: Int
    var lastAttemptAt: Date?
    var lastErrorCode: String?
    var rejectionCode: String?
    var duplicateOfAlertID: UUID?
    var parserName: String?
    var transactionID: UUID?
    var sourceChannelRawValue: String?

    init(
        id: UUID = UUID(),
        sourceIdentity: String,
        contentDigest: String,
        origin: AlertOrigin,
        sourceApplication: String?,
        sourceChannel: AlertSourceChannel? = nil,
        sender: String,
        rawBody: String,
        receivedAt: Date,
        now: Date = .now
    ) {
        self.id = id
        self.sourceIdentity = sourceIdentity
        self.contentDigest = contentDigest
        self.originRawValue = origin.rawValue
        self.sourceApplication = sourceApplication
        self.sourceChannelRawValue = sourceChannel?.rawValue
        self.normalizedSender = AlertSourceIdentity.normalizedSender(sender)
        self.sender = sender
        self.rawBody = rawBody
        self.receivedAt = receivedAt
        self.createdAt = now
        self.updatedAt = now
        self.statusRawValue = AlertStatus.pending.rawValue
        self.attemptCount = 0
    }

    var status: AlertStatus {
        get { AlertStatus(rawValue: statusRawValue) ?? .needsReview }
        set { statusRawValue = newValue.rawValue }
    }

    var origin: AlertOrigin {
        get { AlertOrigin(rawValue: originRawValue) ?? .shortcut }
        set { originRawValue = newValue.rawValue }
    }

    var sourceChannel: AlertSourceChannel {
        get {
            if let sourceChannelRawValue, let parsed = AlertSourceChannel(rawValue: sourceChannelRawValue) {
                return parsed
            }
            if origin == .manual {
                return .manual
            }
            if let app = sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                !app.isEmpty,
                app != "messages",
                app != "sms"
            {
                if app.contains("wallet") && rawBody.hasPrefix("[Apple Wallet Tap]") {
                    return .walletTap
                }
                if ["mail", "gmail", "outlook", "spark", "yahoo mail"].contains(app) {
                    return .emailNotification
                }
                return .appNotification
            }
            return .sms
        }
        set { sourceChannelRawValue = newValue.rawValue }
    }

    func eraseSensitiveEvidence(now: Date = .now) {
        sender = ""
        rawBody = ""
        sourceApplication = nil
        normalizedSender = ""
        updatedAt = now
    }
}

@Model
final class Transaction {
    @Attribute(.unique) var id: UUID
    var amountMinorUnits: Int64
    var currencyCode: String
    var merchant: String
    var occurredAt: Date
    var directionRawValue: String
    var accountID: UUID?
    var accountLabel: String?
    var isEdited: Bool
    var createdAt: Date
    var updatedAt: Date
    var parserName: String
    var reviewStateRawValue: String
    var sourceAlertID: UUID
    var amountEvidenceText: String
    var dateEvidenceText: String?

    init(
        id: UUID = UUID(),
        amountMinorUnits: Int64,
        currencyCode: String,
        merchant: String,
        occurredAt: Date,
        direction: TransactionDirection,
        accountID: UUID?,
        accountLabel: String?,
        isEdited: Bool = false,
        parserName: String,
        reviewState: ReviewState,
        sourceAlertID: UUID,
        amountEvidenceText: String,
        dateEvidenceText: String?,
        now: Date = .now
    ) {
        self.id = id
        self.amountMinorUnits = amountMinorUnits
        self.currencyCode = currencyCode
        self.merchant = merchant
        self.occurredAt = occurredAt
        self.directionRawValue = direction.rawValue
        self.accountID = accountID
        self.accountLabel = accountLabel
        self.isEdited = isEdited
        self.createdAt = now
        self.updatedAt = now
        self.parserName = parserName
        self.reviewStateRawValue = reviewState.rawValue
        self.sourceAlertID = sourceAlertID
        self.amountEvidenceText = amountEvidenceText
        self.dateEvidenceText = dateEvidenceText
    }

    var direction: TransactionDirection {
        get { TransactionDirection(rawValue: directionRawValue) ?? .debit }
        set { directionRawValue = newValue.rawValue }
    }

    var reviewState: ReviewState {
        get { ReviewState(rawValue: reviewStateRawValue) ?? .needsReview }
        set { reviewStateRawValue = newValue.rawValue }
    }

    var counterparty: String {
        get { merchant }
        set { merchant = newValue }
    }

    var decimalAmount: Decimal {
        let scale = CurrencyFormatter.supportedScales[currencyCode.uppercased()] ?? 2
        let divisor = pow(Decimal(10), scale)
        return Decimal(amountMinorUnits) / divisor
    }
}

nonisolated private func pow(_ base: Decimal, _ exponent: Int) -> Decimal {
    guard exponent > 0 else { return 1 }
    return (0..<exponent).reduce(Decimal(1)) { partial, _ in partial * base }
}

@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var name: String
    var bank: String
    var kindRawValue: String
    var accountKindRawValue: String?
    var suffix: String?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        bank: String,
        kind: AccountKind,
        accountKind: AccountResolutionKind? = nil,
        suffix: String?,
        now: Date = .now
    ) {
        self.id = id
        self.name = name
        self.bank = bank
        self.kindRawValue = kind.rawValue
        self.accountKindRawValue = accountKind?.rawValue
        self.suffix = suffix
        self.createdAt = now
        self.updatedAt = now
    }

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRawValue) ?? .unknown }
        set { kindRawValue = newValue.rawValue }
    }

    var resolutionKind: AccountResolutionKind {
        get {
            if let accountKindRawValue, let parsed = AccountResolutionKind(rawValue: accountKindRawValue) {
                return parsed
            }
            switch kind {
            case .card:
                return .card
            case .account:
                return suffix == nil && name.contains("@") ? .vpa : .bankAccount
            case .unknown:
                return .paymentApp
            }
        }
        set { accountKindRawValue = newValue.rawValue }
    }
}

@Model
final class TransactionLinkedAlert {
    @Attribute(.unique) var id: UUID
    var transactionID: UUID
    var sourceAlertID: UUID
    var sourceChannelRawValue: String
    var sourceApplication: String?
    var sender: String
    var rawBody: String
    var receivedAt: Date
    var isPrimary: Bool
    var referenceIDsRawValue: String
    var embeddedTimestampEpochMs: Int64?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        transactionID: UUID,
        sourceAlertID: UUID,
        sourceChannel: AlertSourceChannel,
        sourceApplication: String?,
        sender: String,
        rawBody: String,
        receivedAt: Date,
        isPrimary: Bool,
        referenceIDs: [String] = [],
        embeddedTimestampEpochMs: Int64? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.transactionID = transactionID
        self.sourceAlertID = sourceAlertID
        self.sourceChannelRawValue = sourceChannel.rawValue
        self.sourceApplication = sourceApplication
        self.sender = sender
        self.rawBody = rawBody
        self.receivedAt = receivedAt
        self.isPrimary = isPrimary
        self.referenceIDsRawValue = referenceIDs.joined(separator: "\n")
        self.embeddedTimestampEpochMs = embeddedTimestampEpochMs
        self.createdAt = createdAt
    }

    var sourceChannel: AlertSourceChannel {
        get { AlertSourceChannel(rawValue: sourceChannelRawValue) ?? .sms }
        set { sourceChannelRawValue = newValue.rawValue }
    }

    var referenceIDs: [String] {
        get { referenceIDsRawValue.split(separator: "\n").map(String.init) }
        set { referenceIDsRawValue = newValue.joined(separator: "\n") }
    }
}
