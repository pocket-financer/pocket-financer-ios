import Foundation
import SwiftData
import XCTest

@testable import PocketFinancer

final class LiveEngineCoordinatorTests: XCTestCase {
    func testLiveEngineStageMapsCoordinatorTraceEventsAccurately() {
        XCTAssertEqual(LiveEngineStage.stage(forTraceStage: "claim", status: "completed"), .prefilter)
        XCTAssertEqual(LiveEngineStage.stage(forTraceStage: "prefilter", status: "completed"), .prefilter)
        XCTAssertEqual(LiveEngineStage.stage(forTraceStage: "analysis", status: "completed"), .prefilter)
        XCTAssertEqual(LiveEngineStage.stage(forTraceStage: "triage", status: "completed"), .localContext)
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "selector_execution", status: "running"),
            .localContext
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "selector_execution", status: "completed"),
            .groundedSelection
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "selector_execution", status: "failed"),
            .groundedSelection
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "selector_validation", status: "completed"),
            .groundedSelection
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "reconstruction", status: "completed"),
            .groundedSelection
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "account_resolution", status: "completed"),
            .groundedSelection
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "persistence_gate", status: "completed"),
            .encryptedPersistence
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "settlement", status: "completed"),
            .encryptedPersistence
        )
        XCTAssertEqual(
            LiveEngineStage.stage(forTraceStage: "settlement", status: "retained"),
            .encryptedPersistence
        )
    }

    @MainActor
    func testLiveEngineCoordinatorTransitionsThroughAllStagesAndResetsToIdle() async {
        let coordinator = LiveEngineCoordinator()
        XCTAssertFalse(coordinator.isActive)
        XCTAssertNil(coordinator.activeAlert)

        let sessionToken = coordinator.beginSession()
        let alertID = UUID()
        let operationID = UUID()

        coordinator.beginAlert(
            id: alertID,
            sender: "  ",
            body: TestFixtures.validBody,
            index: 2,
            total: 3,
            sessionToken: sessionToken
        )

        XCTAssertTrue(coordinator.isActive)
        XCTAssertEqual(coordinator.activeAlert?.alertID, alertID)
        XCTAssertEqual(coordinator.activeAlert?.trimmedSender, "")
        XCTAssertEqual(coordinator.activeAlert?.stage, .prefilter)
        XCTAssertEqual(coordinator.activeAlert?.stageSummary, "2/3 · Prefilter")

        let observer = coordinator.makeObserver(for: alertID, sessionToken: sessionToken)
        await observer.didReceive(
            SmsProcessingObserverEvent(
                operationID: operationID,
                sequence: 1,
                stage: "selector_execution",
                status: "running",
                reasonCodes: []
            )
        )
        XCTAssertEqual(coordinator.activeAlert?.stage, .localContext)
        XCTAssertEqual(coordinator.activeAlert?.stageSummary, "2/3 · Model Context")

        await observer.didReceive(
            SmsProcessingObserverEvent(
                operationID: operationID,
                sequence: 2,
                stage: "selector_validation",
                status: "completed",
                reasonCodes: []
            )
        )
        XCTAssertEqual(coordinator.activeAlert?.stage, .groundedSelection)

        await observer.didReceive(
            SmsProcessingObserverEvent(
                operationID: operationID,
                sequence: 3,
                stage: "prefilter",
                status: "completed",
                reasonCodes: []
            )
        )
        XCTAssertEqual(coordinator.activeAlert?.stage, .groundedSelection)

        await observer.didReceive(
            SmsProcessingObserverEvent(
                operationID: operationID,
                sequence: 4,
                stage: "settlement",
                status: "completed",
                reasonCodes: []
            )
        )
        XCTAssertEqual(coordinator.activeAlert?.stage, .encryptedPersistence)

        coordinator.finishAlert(id: alertID, sessionToken: sessionToken)
        XCTAssertNil(coordinator.activeAlert)
        XCTAssertFalse(coordinator.isActive)

        coordinator.finishSession(sessionToken)
        XCTAssertFalse(coordinator.isStopping)
    }

    @MainActor
    func testLiveEngineCoordinatorStopCancelsActiveTaskAndResetsOnSessionFinish() async {
        let coordinator = LiveEngineCoordinator()
        let sessionToken = coordinator.beginSession()
        let alertID = UUID()
        let task = Task<Void, Never> {
            try? await Task.sleep(for: .seconds(30))
        }
        coordinator.registerTask(task, for: sessionToken)
        coordinator.beginAlert(
            id: alertID,
            sender: "AX-HDFCBK",
            body: TestFixtures.validBody,
            index: 1,
            total: 1,
            sessionToken: sessionToken
        )

        coordinator.presentInspector()
        XCTAssertTrue(coordinator.isInspectorPresented)

        coordinator.stopActiveProcessing()
        XCTAssertTrue(coordinator.isStopping)
        XCTAssertTrue(task.isCancelled)

        await task.value
        coordinator.finishSession(sessionToken)
        XCTAssertFalse(coordinator.isStopping)
        XCTAssertFalse(coordinator.isActive)
    }

    @MainActor
    func testDeduplicatorSuppressesActiveAlertAndPreservesDistinctQueuedAlerts() {
        let activeAlert = TestFixtures.makeAlert(body: TestFixtures.validBody, sender: "AX-HDFCBK")
        activeAlert.status = .processing

        let waitingAlert = TestFixtures.makeAlert(
            body: "ICICI Bank: Rs.250.00 debited from card XX4321 at Coffee House.",
            sender: "AX-ICICIB"
        )
        waitingAlert.status = .pending

        let reviewAlert = TestFixtures.makeAlert(body: TestFixtures.validBody, sender: "AX-SBIINB")
        reviewAlert.status = .needsReview

        let deduplicated = LiveEngineDeduplicator.deduplicatedQueuedAlerts(
            [activeAlert, waitingAlert, reviewAlert],
            activeAlertID: activeAlert.id
        )
        XCTAssertEqual(deduplicated.map(\.id), [waitingAlert.id])

        let whenIdle = LiveEngineDeduplicator.deduplicatedQueuedAlerts(
            [activeAlert, waitingAlert, reviewAlert],
            activeAlertID: nil
        )
        XCTAssertEqual(whenIdle.map(\.id), [activeAlert.id, waitingAlert.id])
    }

    func testReviewBadgeCountSumsUnrepresentedAlertsAndNeedsReviewTransactionsWithoutDoubleCounting() {
        let representedTxID = UUID()
        let secondReviewTxID = UUID()
        let confirmedTxID = UUID()

        let count = LiveEngineDeduplicator.reviewBadgeCount(
            reviewTransactionIDs: [representedTxID, secondReviewTxID],
            alerts: [
                (status: .needsReview, transactionID: representedTxID),
                (status: .needsReview, transactionID: nil),
                (status: .needsReview, transactionID: confirmedTxID),
                (status: .pending, transactionID: nil),
                (status: .imported, transactionID: nil),
            ]
        )

        XCTAssertEqual(count, 4)
        XCTAssertEqual(LiveEngineDeduplicator.reviewBadgeCount(reviewTransactionIDs: [], alerts: []), 0)
    }

    @MainActor
    func testIngestionObserverDrivesStagesDuringPendingDrainAndReturnsIdle() async throws {
        let restoreCurrency = TestFixtures.usePrimaryCurrency("INR")
        defer { restoreCurrency() }

        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let coordinator = LiveEngineCoordinator()
        let sessionToken = coordinator.beginSession()

        let alert = TestFixtures.makeAlert(body: TestFixtures.validBody, sender: "AX-HDFCBK")
        context.insert(alert)
        try context.save()

        let rawOutput = try TestFixtures.strictPostedOutput(for: TestFixtures.validBody)
        let service = AlertIngestionService(
            context: context,
            smsExtractor: FixedSmsExtractor(rawOutput: rawOutput),
            extractorEligibilityOverride: true,
            liveObserver: coordinator.makeIngestionObserver(sessionToken: sessionToken)
        )

        let completed = await service.processPending(limit: 8)
        XCTAssertEqual(completed, 1)

        coordinator.finishSession(sessionToken)
        XCTAssertNil(coordinator.activeAlert)
        XCTAssertFalse(coordinator.isActive)
        XCTAssertEqual(alert.status, .needsReview)
    }
}
