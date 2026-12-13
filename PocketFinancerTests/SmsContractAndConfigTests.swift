import Foundation
import SwiftData
import XCTest

@testable import PocketFinancer

@MainActor
final class SmsContractAndConfigTests: XCTestCase {
    func testContractAssetsVerifyManifestPromptsSchemasProfilesAndRejectInvalidPaths() throws {
        let bundle = try SmsContractAssets.verify()

        XCTAssertEqual(bundle.releaseID, "pocketfinancer.alert-pipeline/2")
        XCTAssertEqual(bundle.duplicateWindowMilliseconds, 300_000)
        XCTAssertEqual(bundle.artifactsByPath.count, 20)
        XCTAssertEqual(SmsContractAssets.requiredIOSAssetPaths.count, 18)

        for path in SmsContractAssets.requiredIOSAssetPaths {
            XCTAssertEqual(try bundle.sha256(forRelativePath: path).count, 64, path)
        }

        let prompt = try SmsContractAssets.extractorPrompt()
        XCTAssertTrue(prompt.contains("pocketfinancer.apple-fm-extractor-prompt/2"))
        XCTAssertTrue(prompt.contains(#""posted""#))

        let appCatalog = try SmsContractAssets.appCatalog()
        XCTAssertEqual(appCatalog.contract, "pocketfinancer.app-catalog/1")
        XCTAssertEqual(appCatalog.apps.count, 69)

        let flatSchema = try SmsContractAssets.appleFlatSchema()
        let required = try XCTUnwrap(flatSchema["required"] as? [String])
        XCTAssertEqual(required.count, 18)

        let codes = try SmsContractAssets.currentISO4217CurrencyCodes()
        XCTAssertTrue(codes.contains("INR"))
        XCTAssertTrue(codes.contains("USD"))
        XCTAssertTrue(codes.contains("EUR"))

        XCTAssertThrowsError(try bundle.sha256(forRelativePath: "profiles/does-not-exist.json")) { error in
            XCTAssertEqual(error as? SmsContractAssetError, .configurationIntegrityFailure)
        }
        let unsafePaths = [
            "",
            "/etc/passwd",
            "../release-manifest.json",
            "profiles\\currency.json",
            "profiles/./currency.json",
        ]
        for unsafePath in unsafePaths {
            XCTAssertThrowsError(try SmsContractAssets.loadData(forRelativePath: unsafePath)) { error in
                XCTAssertEqual(error as? SmsContractAssetError, .configurationIntegrityFailure)
            }
        }
    }

    func testContractAssetsCacheMainBundleVerificationAndStillDetectTamperedBundles() throws {
        SmsContractAssets.resetCacheForTesting()
        XCTAssertEqual(SmsContractAssets.mainBundleVerificationCountForTesting, 0)

        let first = try SmsContractAssets.verify()
        let second = try SmsContractAssets.verify()
        _ = try SmsContractAssets.extractorPrompt()
        _ = try SmsContractAssets.extractorPrompt()
        let codesFirst = try SmsContractAssets.currentISO4217CurrencyCodes()
        let codesSecond = try SmsContractAssets.currentISO4217CurrencyCodes()

        XCTAssertEqual(first, second)
        XCTAssertEqual(codesFirst, codesSecond)
        XCTAssertEqual(SmsContractAssets.mainBundleVerificationCountForTesting, 1)

        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("sms-contract-cache-test-\(UUID().uuidString)", isDirectory: true)
        let smsRoot = tempDirectory.appendingPathComponent("SmsProcessing", isDirectory: true)
        try FileManager.default.createDirectory(at: smsRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }

        let allPaths = ["release-manifest.json"] + SmsContractAssets.requiredIOSAssetPaths
        for relativePath in allPaths {
            let destination = smsRoot.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try SmsContractAssets.loadData(forRelativePath: relativePath)
            try data.write(to: destination)
        }

        let tempBundle = try XCTUnwrap(Bundle(url: tempDirectory))
        let verifiedTemp = try SmsContractAssets.verify(in: tempBundle)
        XCTAssertEqual(verifiedTemp.manifestSHA256, first.manifestSHA256)

        let promptURL = smsRoot.appendingPathComponent("prompts/apple-fm-sms-extractor.txt")
        try Data("tampered prompt".utf8).write(to: promptURL)
        XCTAssertThrowsError(try SmsContractAssets.verify(in: tempBundle)) { error in
            XCTAssertEqual(error as? SmsContractAssetError, .configurationIntegrityFailure)
        }
    }

    func testSnapshotFactoryProducesVerifiableAutomaticFlatGuidedConfiguration() throws {
        let restoreStrict = TestFixtures.useStrictSpanCoordinates(nil)
        defer { restoreStrict() }
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let alert = TestFixtures.makeAlert()
        context.insert(alert)
        try context.save()

        let snapshot = try SmsOperationSnapshotFactory(context: context).create(
            sourceAlertID: alert.id,
            trigger: "automatic_recovery",
            primaryCurrency: "INR",
            enabledProfiles: ["core-en", "india"],
            extractorEligibilityOverride: true,
            now: TestFixtures.receivedAt
        )

        XCTAssertTrue(SmsProcessingJSON.configurationMatches(snapshot))
        XCTAssertEqual(snapshot.configuration.contract, "pocketfinancer.alert-pipeline/2")
        XCTAssertEqual(snapshot.configuration.trigger, "background_recovery")
        XCTAssertEqual(snapshot.configuration.extractor.modelIdentityKind, "system_managed_runtime")
        XCTAssertNil(snapshot.configuration.extractor.modelFileSHA256)
        XCTAssertEqual(snapshot.configuration.extractor.wireTransport, "apple_fm_guided_flat")
        XCTAssertFalse(snapshot.configuration.extractor.grammarEnabled)
        XCTAssertNil(snapshot.configuration.extractor.grammarSHA256)
        XCTAssertFalse(snapshot.configuration.extractor.strictSpanCoordinates)
        XCTAssertEqual(snapshot.configuration.persistencePolicy.rolloutMode, "automatic")

        let document = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(snapshot.configurationJSON.utf8)) as? [String: Any]
        )
        let extractor = try XCTUnwrap(document["extractor"] as? [String: Any])
        XCTAssertTrue(document["parent_operation_id"] is NSNull)
        XCTAssertTrue(extractor["ineligibility_reason"] is NSNull)
        XCTAssertTrue(extractor["model_file_sha256"] is NSNull)
        XCTAssertTrue(extractor["grammar_sha256"] is NSNull)
        XCTAssertEqual(extractor["strict_span_coordinates"] as? Bool, false)
        XCTAssertEqual(document["config_hash"] as? String, snapshot.configurationHash)

        let strictSnapshot = try SmsOperationSnapshotFactory(context: context).create(
            sourceAlertID: alert.id,
            trigger: "manual",
            primaryCurrency: "INR",
            enabledProfiles: ["core-en", "india"],
            strictSpanCoordinates: true,
            extractorEligibilityOverride: true,
            now: TestFixtures.receivedAt
        )
        XCTAssertTrue(SmsProcessingJSON.configurationMatches(strictSnapshot))
        XCTAssertTrue(strictSnapshot.configuration.extractor.strictSpanCoordinates)
        let strictDoc = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(strictSnapshot.configurationJSON.utf8)) as? [String: Any]
        )
        let strictExtractor = try XCTUnwrap(strictDoc["extractor"] as? [String: Any])
        XCTAssertEqual(strictExtractor["strict_span_coordinates"] as? Bool, true)

        func rehashedMatch(mutatingExtractor: (inout [String: Any]) -> Void) throws -> Bool {
            var payload = try XCTUnwrap(
                JSONSerialization.jsonObject(with: Data(snapshot.configurationJSON.utf8)) as? [String: Any]
            )
            payload.removeValue(forKey: "config_hash")
            var mutatedExtractor = try XCTUnwrap(payload["extractor"] as? [String: Any])
            mutatingExtractor(&mutatedExtractor)
            payload["extractor"] = mutatedExtractor
            let canonicalPayload = try SmsProcessingJSON.canonical(payload)
            let hash = CanonicalJSON.sha256(canonicalPayload)
            payload["config_hash"] = hash
            let fullJSON = try SmsProcessingJSON.canonical(payload)
            return SmsProcessingJSON.configurationMatches(
                configurationJSON: fullJSON,
                configurationHash: hash
            )
        }

        XCTAssertTrue(try rehashedMatch { $0.removeValue(forKey: "strict_span_coordinates") })
        XCTAssertFalse(try rehashedMatch { $0["strict_span_coordinates"] = 1 })
        XCTAssertFalse(try rehashedMatch { $0["strict_span_coordinates"] = "true" })
        XCTAssertFalse(try rehashedMatch { $0["strict_span_coordinates"] = NSNull() })

        XCTAssertFalse(
            SmsProcessingJSON.configurationMatches(
                configurationJSON: snapshot.configurationJSON.replacingOccurrences(
                    of: "automatic",
                    with: "review_only"
                ),
                configurationHash: snapshot.configurationHash
            )
        )
        XCTAssertFalse(
            SmsProcessingJSON.configurationMatches(
                configurationJSON: snapshot.configurationJSON,
                configurationHash: String(repeating: "0", count: 64)
            )
        )
    }

    func testSnapshotFactoryRejectsInvalidCurrencyProfilesOrMissingReferences() throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let alert = TestFixtures.makeAlert()
        context.insert(alert)
        try context.save()
        let factory = SmsOperationSnapshotFactory(context: context)

        XCTAssertThrowsError(
            try factory.create(
                sourceAlertID: alert.id,
                trigger: "manual",
                primaryCurrency: "ZZZ",
                enabledProfiles: ["core-en"]
            )
        ) { error in
            XCTAssertEqual(error as? SmsProcessingStoreError, .configurationMismatch)
        }
        XCTAssertThrowsError(
            try factory.create(
                sourceAlertID: alert.id,
                trigger: "manual",
                primaryCurrency: "INR",
                enabledProfiles: ["core-en", "core-en"]
            )
        ) { error in
            XCTAssertEqual(error as? SmsProcessingStoreError, .configurationMismatch)
        }
        XCTAssertThrowsError(
            try factory.create(
                sourceAlertID: alert.id,
                trigger: "manual",
                primaryCurrency: "INR",
                enabledProfiles: ["unknown-profile"]
            )
        ) { error in
            XCTAssertEqual(error as? SmsProcessingStoreError, .configurationMismatch)
        }
        XCTAssertThrowsError(
            try factory.create(
                sourceAlertID: UUID(),
                trigger: "manual",
                primaryCurrency: "INR",
                enabledProfiles: ["core-en"]
            )
        ) { error in
            XCTAssertEqual(error as? SmsProcessingStoreError, .sourceNotFound)
        }
        XCTAssertThrowsError(
            try factory.create(
                sourceAlertID: alert.id,
                parentOperationID: UUID(),
                trigger: "retry",
                primaryCurrency: "INR",
                enabledProfiles: ["core-en"]
            )
        ) { error in
            XCTAssertEqual(error as? SmsProcessingStoreError, .operationNotFound)
        }
    }

    func testProcessingJSONBuildsRequestsAccountsAndPersistenceGateDecisions() throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext
        let alert = TestFixtures.makeAlert()
        context.insert(alert)
        try context.save()
        let snapshot = try TestFixtures.makeSnapshot(context: context, alert: alert)
        let analysis = try StructuralSmsAnalyzer().analyze(source: alert.rawBody, operation: snapshot)

        let requestJSON = try SmsProcessingJSON.request(
            source: alert.rawBody,
            sender: "AX-HDFC123",
            analysis: analysis,
            configuration: snapshot.configuration
        )
        let requestObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(requestJSON.utf8)) as? [String: Any]
        )
        XCTAssertEqual(requestObject["contract"] as? String, "pocketfinancer.alert-extractor-input/2")
        XCTAssertEqual(requestObject["output_contract"] as? String, "pocketfinancer.alert-extractor/2")
        XCTAssertEqual(requestObject["sender_family"] as? String, "hdfc#")
        XCTAssertEqual(requestObject["source_channel"] as? String, "sms")

        let emptySenderRequest = try SmsProcessingJSON.request(
            source: alert.rawBody,
            sender: "   ",
            analysis: analysis,
            configuration: snapshot.configuration
        )
        let emptySenderObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(emptySenderRequest.utf8)) as? [String: Any]
        )
        XCTAssertEqual(emptySenderObject["sender_family"] as? String, "unknown")

        let accountID = UUID()
        let uniqueSuffix = SmsProcessingJSON.account(.unique(accountID: accountID), reference: "1234")
        XCTAssertEqual(uniqueSuffix["status"] as? String, "uniquely_resolved")
        XCTAssertEqual(uniqueSuffix["normalized_reference"] as? String, "suffix:1234")
        XCTAssertEqual(uniqueSuffix["matched_alias_hash"] as? String, CanonicalJSON.sha256("suffix:1234"))

        let uniqueVPA = SmsProcessingJSON.account(.unique(accountID: accountID), reference: "user@bank")
        XCTAssertEqual(uniqueVPA["normalized_reference"] as? String, "vpa:user@bank")
        XCTAssertEqual(uniqueVPA["matched_alias_hash"] as? String, CanonicalJSON.sha256("vpa:user@bank"))

        let ambiguous = SmsProcessingJSON.account(.ambiguous(accountIDs: [UUID(), UUID()]), reference: "1234")
        XCTAssertEqual(ambiguous["status"] as? String, "ambiguous")
        XCTAssertEqual(ambiguous["match_count"] as? Int, 2)
        XCTAssertEqual(SmsProcessingJSON.accountReasons(.ambiguous(accountIDs: [])), ["account_resolution_ambiguous"])

        let eligible = SmsProcessingJSON.gate(
            posted: true,
            accountReason: nil,
            duplicateStatus: "clear",
            rolloutMode: "automatic"
        )
        XCTAssertEqual(eligible["result"] as? String, "eligible")
        XCTAssertEqual(eligible["primary_reason"] as? String, "persistence_all_gates_passed")

        let duplicate = SmsProcessingJSON.gate(
            posted: true,
            accountReason: nil,
            duplicateStatus: "possible_duplicate",
            rolloutMode: "automatic"
        )
        XCTAssertEqual(duplicate["result"] as? String, "review_required")
        XCTAssertEqual(duplicate["primary_reason"] as? String, "duplicate_possible")

        let unresolved = SmsProcessingJSON.gate(
            posted: true,
            accountReason: "account_resolution_unresolved",
            duplicateStatus: "clear",
            rolloutMode: "automatic"
        )
        XCTAssertEqual(unresolved["result"] as? String, "review_required")
        XCTAssertEqual(unresolved["primary_reason"] as? String, "account_resolution_unresolved")

        let notPosted = SmsProcessingJSON.gate(
            posted: false,
            accountReason: nil,
            duplicateStatus: "clear",
            rolloutMode: "automatic"
        )
        XCTAssertEqual(notPosted["result"] as? String, "not_posted")
        XCTAssertEqual(notPosted["primary_reason"] as? String, "persistence_not_posted")

        let blockedByMode = SmsProcessingJSON.gate(
            posted: true,
            accountReason: nil,
            duplicateStatus: "clear",
            rolloutMode: "review_only"
        )
        XCTAssertEqual(blockedByMode["result"] as? String, "blocked_by_mode")
        XCTAssertEqual(blockedByMode["primary_reason"] as? String, "persistence_blocked_by_rollout_mode")

        let checksRaw = try SmsProcessingJSON.checksJSON(
            posted: true,
            accountReason: nil,
            duplicateStatus: "clear",
            rolloutMode: "automatic"
        )
        let checks = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(checksRaw.utf8)) as? [[String: Any]]
        )
        XCTAssertEqual(checks.count, 11)
        XCTAssertTrue(checks.allSatisfy { ($0["passed"] as? Bool) == true })
    }

    func testSnapshotFactoryEligibilityHonorsUITestingFlagAndExplicitOverride() {
        XCTAssertFalse(
            SmsOperationSnapshotFactory.resolveEligibility(
                override: nil,
                arguments: ["--ui-testing-extractor-unavailable"]
            )
        )
        XCTAssertTrue(
            SmsOperationSnapshotFactory.resolveEligibility(
                override: true,
                arguments: ["--ui-testing-extractor-unavailable"]
            )
        )
        XCTAssertFalse(SmsOperationSnapshotFactory.resolveEligibility(override: false, arguments: []))
    }
}
