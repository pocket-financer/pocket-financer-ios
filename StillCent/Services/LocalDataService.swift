import Foundation
import SwiftData

nonisolated struct StorageDiagnostic: Equatable, Sendable {
    let pending: Int
    let needsReview: Int
    let imported: Int
    let rejected: Int
    let duplicates: Int

    static func from(statuses: [AlertStatus]) -> StorageDiagnostic {
        StorageDiagnostic(
            pending: statuses.count { $0 == .pending || $0 == .processing },
            needsReview: statuses.count { $0 == .needsReview },
            imported: statuses.count { $0 == .imported },
            rejected: statuses.count { $0 == .rejected },
            duplicates: statuses.count { $0 == .duplicate }
        )
    }
}

@MainActor
struct LocalDataService {
    let context: ModelContext

    func diagnostics() -> StorageDiagnostic {
        let alerts = (try? context.fetch(FetchDescriptor<InboxAlert>())) ?? []
        return StorageDiagnostic.from(statuses: alerts.map(\.status))
    }

    func eraseAll() throws {
        // Prevent suspended parser work from writing snapshots or ledger rows after the
        // owner has completed an erase. Existing model work may finish in memory, but it
        // no longer owns permission to mutate the protected store.
        AlertIngestionService.invalidateAllProcessingClaims()
        SmsProcessingStore.invalidateForErase(container: context.container)

        do {
            for receipt in try context.fetch(FetchDescriptor<SmsTraceImportReceipt>()) {
                context.delete(receipt)
            }
            for releaseState in try context.fetch(FetchDescriptor<SmsContractReleaseState>()) {
                context.delete(releaseState)
            }
            for alias in try context.fetch(FetchDescriptor<SmsAccountAlias>()) {
                context.delete(alias)
            }
            for revision in try context.fetch(FetchDescriptor<SmsTransactionRevision>()) {
                context.delete(revision)
            }
            for snapshot in try context.fetch(FetchDescriptor<SmsLegacyTransactionSnapshot>()) {
                context.delete(snapshot)
            }
            for feedback in try context.fetch(FetchDescriptor<SmsUserFeedbackEvent>()) {
                context.delete(feedback)
            }
            for review in try context.fetch(FetchDescriptor<SmsReviewCase>()) {
                context.delete(review)
            }
            for decision in try context.fetch(FetchDescriptor<SmsPersistenceDecision>()) {
                context.delete(decision)
            }
            for result in try context.fetch(FetchDescriptor<SmsReconstructedResult>()) {
                context.delete(result)
            }
            for event in try context.fetch(FetchDescriptor<SmsProcessingTraceEvent>()) {
                context.delete(event)
            }
            for attempt in try context.fetch(FetchDescriptor<SmsSelectorAttempt>()) {
                context.delete(attempt)
            }
            for analysis in try context.fetch(FetchDescriptor<SmsProcessingAnalysis>()) {
                context.delete(analysis)
            }
            for operation in try context.fetch(FetchDescriptor<SmsProcessingOperation>()) {
                context.delete(operation)
            }
            for metadata in try context.fetch(FetchDescriptor<SmsSourceMetadataEvent>()) {
                context.delete(metadata)
            }
            for filterRun in try context.fetch(FetchDescriptor<DeterministicFilterRun>()) {
                context.delete(filterRun)
            }
            for snapshot in try context.fetch(FetchDescriptor<StructuredGenerationSnapshot>()) {
                context.delete(snapshot)
            }
            for run in try context.fetch(FetchDescriptor<ExtractionRun>()) {
                context.delete(run)
            }
            for transaction in try context.fetch(FetchDescriptor<Transaction>()) {
                context.delete(transaction)
            }
            for linkedAlert in try context.fetch(FetchDescriptor<TransactionLinkedAlert>()) {
                context.delete(linkedAlert)
            }
            for account in try context.fetch(FetchDescriptor<Account>()) {
                context.delete(account)
            }
            for alert in try context.fetch(FetchDescriptor<InboxAlert>()) {
                context.delete(alert)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
