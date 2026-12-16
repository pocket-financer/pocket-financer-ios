import Foundation
import SwiftData

enum StillCentSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [StillCentSchemaV7.InboxAlert.self, Transaction.self, StillCentSchemaV7.Account.self]
    }
}

enum StillCentSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            StillCentSchemaV7.InboxAlert.self,
            Transaction.self,
            StillCentSchemaV7.Account.self,
            ExtractionRun.self,
        ]
    }
}

enum StillCentSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            StillCentSchemaV7.InboxAlert.self,
            Transaction.self,
            StillCentSchemaV7.Account.self,
            ExtractionRun.self,
            StructuredGenerationSnapshot.self,
        ]
    }
}

enum StillCentSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            StillCentSchemaV7.InboxAlert.self,
            Transaction.self,
            StillCentSchemaV7.Account.self,
            ExtractionRun.self,
            StructuredGenerationSnapshot.self,
            DeterministicFilterRun.self,
        ]
    }
}

enum StillCentSchemaV5: VersionedSchema {
    static let versionIdentifier = Schema.Version(5, 0, 0)

    /// Frozen V5 shape. Keep this nested historical model unchanged so a store
    /// created by the first native-SMS schema remains recognizable.
    @Model
    final class SmsUserFeedbackEvent {
        @Attribute(.unique) var actionID: UUID
        var reviewCaseID: UUID
        var operationID: UUID
        var transactionRevisionID: UUID?
        var expectedReviewRevision: Int
        var resultingReviewRevision: Int
        var actionRawValue: String
        var actorClassRawValue: String
        var correctionsJSON: String
        var retryConfigurationRawValue: String?
        var canonicalLabelID: String?
        var canonicalLabelRevision: Int?
        var previousEventHash: String?
        var eventHash: String
        var createdAt: Date

        init(
            actionID: UUID,
            reviewCaseID: UUID,
            operationID: UUID,
            transactionRevisionID: UUID?,
            expectedReviewRevision: Int,
            resultingReviewRevision: Int,
            action: String,
            actorClass: String,
            correctionsJSON: String,
            retryConfiguration: String?,
            canonicalLabelID: String? = nil,
            canonicalLabelRevision: Int? = nil,
            previousEventHash: String?,
            eventHash: String,
            createdAt: Date = .now
        ) {
            self.actionID = actionID
            self.reviewCaseID = reviewCaseID
            self.operationID = operationID
            self.transactionRevisionID = transactionRevisionID
            self.expectedReviewRevision = expectedReviewRevision
            self.resultingReviewRevision = resultingReviewRevision
            self.actionRawValue = action
            self.actorClassRawValue = actorClass
            self.correctionsJSON = correctionsJSON
            self.retryConfigurationRawValue = retryConfiguration
            self.canonicalLabelID = canonicalLabelID
            self.canonicalLabelRevision = canonicalLabelRevision
            self.previousEventHash = previousEventHash
            self.eventHash = eventHash
            self.createdAt = createdAt
        }
    }

    static var models: [any PersistentModel.Type] {
        [
            StillCentSchemaV7.InboxAlert.self,
            Transaction.self,
            StillCentSchemaV7.Account.self,
            ExtractionRun.self,
            StructuredGenerationSnapshot.self,
            DeterministicFilterRun.self,
            SmsSourceMetadataEvent.self,
            SmsProcessingOperation.self,
            SmsProcessingAnalysis.self,
            SmsSelectorAttempt.self,
            SmsProcessingTraceEvent.self,
            SmsReconstructedResult.self,
            SmsPersistenceDecision.self,
            SmsReviewCase.self,
            StillCentSchemaV5.SmsUserFeedbackEvent.self,
            SmsTransactionRevision.self,
            SmsAccountAlias.self,
            SmsLegacyTransactionSnapshot.self,
            SmsTraceImportReceipt.self,
        ]
    }
}

enum StillCentSchemaV6: VersionedSchema {
    static let versionIdentifier = Schema.Version(6, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            StillCentSchemaV7.InboxAlert.self,
            Transaction.self,
            StillCentSchemaV7.Account.self,
            ExtractionRun.self,
            StructuredGenerationSnapshot.self,
            DeterministicFilterRun.self,
            SmsSourceMetadataEvent.self,
            SmsProcessingOperation.self,
            SmsProcessingAnalysis.self,
            SmsSelectorAttempt.self,
            SmsProcessingTraceEvent.self,
            SmsReconstructedResult.self,
            SmsPersistenceDecision.self,
            SmsReviewCase.self,
            SmsUserFeedbackEvent.self,
            SmsTransactionRevision.self,
            SmsAccountAlias.self,
            SmsLegacyTransactionSnapshot.self,
            SmsTraceImportReceipt.self,
        ]
    }
}

/// V7 is an explicit durable boundary for the v4 extractor. Historical
/// snapshots retain their versioned payloads and are never reinterpreted.
enum StillCentSchemaV7: VersionedSchema {
    static let versionIdentifier = Schema.Version(7, 0, 0)

    /// Frozen pre-V8 shape (no `sourceChannelRawValue`). Keeps existing
    /// V1..V7 SQLite stores recognizable during lightweight migration to V8.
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

        init(
            id: UUID = UUID(),
            sourceIdentity: String,
            contentDigest: String,
            origin: AlertOrigin,
            sourceApplication: String?,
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
            self.normalizedSender = AlertSourceIdentity.normalizedSender(sender)
            self.sender = sender
            self.rawBody = rawBody
            self.receivedAt = receivedAt
            self.createdAt = now
            self.updatedAt = now
            self.statusRawValue = AlertStatus.pending.rawValue
            self.attemptCount = 0
        }
    }

    /// Frozen pre-V8 shape (no `accountKindRawValue`). Keeps existing
    /// V1..V7 SQLite stores recognizable during lightweight migration to V8.
    @Model
    final class Account {
        @Attribute(.unique) var id: UUID
        var name: String
        var bank: String
        var kindRawValue: String
        var suffix: String?
        var createdAt: Date
        var updatedAt: Date

        init(
            id: UUID = UUID(),
            name: String,
            bank: String,
            kind: AccountKind,
            suffix: String?,
            now: Date = .now
        ) {
            self.id = id
            self.name = name
            self.bank = bank
            self.kindRawValue = kind.rawValue
            self.suffix = suffix
            self.createdAt = now
            self.updatedAt = now
        }
    }

    static var models: [any PersistentModel.Type] {
        StillCentSchemaV6.models + [SmsContractReleaseState.self]
    }
}

/// V8 adds multi-channel alert provenance, canonical account kinds, and
/// `TransactionLinkedAlert` evidence cards for 4-signal cross-source merges.
enum StillCentSchemaV8: VersionedSchema {
    static let versionIdentifier = Schema.Version(8, 0, 0)
    static var models: [any PersistentModel.Type] {
        [
            InboxAlert.self,
            Transaction.self,
            Account.self,
            ExtractionRun.self,
            StructuredGenerationSnapshot.self,
            DeterministicFilterRun.self,
            SmsSourceMetadataEvent.self,
            SmsProcessingOperation.self,
            SmsProcessingAnalysis.self,
            SmsSelectorAttempt.self,
            SmsProcessingTraceEvent.self,
            SmsReconstructedResult.self,
            SmsPersistenceDecision.self,
            SmsReviewCase.self,
            SmsUserFeedbackEvent.self,
            SmsTransactionRevision.self,
            SmsAccountAlias.self,
            SmsLegacyTransactionSnapshot.self,
            SmsTraceImportReceipt.self,
            SmsContractReleaseState.self,
            TransactionLinkedAlert.self,
        ]
    }
}

enum StillCentMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [
            StillCentSchemaV1.self,
            StillCentSchemaV2.self,
            StillCentSchemaV3.self,
            StillCentSchemaV4.self,
            StillCentSchemaV5.self,
            StillCentSchemaV6.self,
            StillCentSchemaV7.self,
            StillCentSchemaV8.self,
        ]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(
                fromVersion: StillCentSchemaV1.self,
                toVersion: StillCentSchemaV2.self
            ),
            .lightweight(
                fromVersion: StillCentSchemaV2.self,
                toVersion: StillCentSchemaV3.self
            ),
            .lightweight(
                fromVersion: StillCentSchemaV3.self,
                toVersion: StillCentSchemaV4.self
            ),
            .lightweight(
                fromVersion: StillCentSchemaV4.self,
                toVersion: StillCentSchemaV5.self
            ),
            .lightweight(
                fromVersion: StillCentSchemaV5.self,
                toVersion: StillCentSchemaV6.self
            ),
            .lightweight(
                fromVersion: StillCentSchemaV6.self,
                toVersion: StillCentSchemaV7.self
            ),
            .lightweight(
                fromVersion: StillCentSchemaV7.self,
                toVersion: StillCentSchemaV8.self
            ),
        ]
    }
}
