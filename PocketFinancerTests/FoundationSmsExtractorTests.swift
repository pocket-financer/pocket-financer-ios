import Foundation
import FoundationModels
import XCTest

@testable import PocketFinancer

final class FoundationSmsExtractorTests: XCTestCase {
    func testFlatExtractionEncodingMatchesRequiredAppleFlatSchemaKeys() throws {
        let flat = FlatSmsExtraction(
            decision: "posted",
            amountValue: "500.00",
            amountCurrency: "INR",
            amountStart: 0,
            amountEnd: 10,
            amountText: "INR 500.00",
            directionValue: "debit",
            directionStart: 11,
            directionEnd: 18,
            directionText: "debited",
            accountReference: "XX1234",
            accountStart: 24,
            accountEnd: 30,
            accountText: "XX1234",
            counterpartyValue: "Demo Store",
            counterpartyStart: 34,
            counterpartyEnd: 44,
            counterpartyText: "Demo Store"
        )
        let encoded = try JSONEncoder().encode(flat)
        let decoded = try JSONDecoder().decode(FlatSmsExtraction.self, from: encoded)
        XCTAssertEqual(decoded, flat)

        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        let schema = try SmsContractAssets.appleFlatSchema()
        let required = try XCTUnwrap(schema["required"] as? [String])
        XCTAssertEqual(Set(object.keys), Set(required))
    }

    func testInstructionsLoadVerifiedAppleFoundationModelsPrompt() throws {
        let instructions = try FoundationSmsExtractor.instructions()

        XCTAssertTrue(instructions.contains("pocketfinancer.apple-fm-extractor-prompt/2"))
        XCTAssertTrue(instructions.contains(#""posted""#))
    }

    func testSystemLanguageModelUsesPermissiveContentTransformationsGuardrails() {
        XCTAssertEqual(
            FoundationSmsExtractor.systemModelAPIDescription,
            "SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)"
        )
        #if canImport(FoundationModels)
            let configuredModel = FoundationSmsExtractor.makeSystemLanguageModel()
            let extractor = FoundationSmsExtractor(model: configuredModel)
            XCTAssertEqual(
                type(of: extractor).runtimeProfileJSON,
                SmsFlatExtractionProjector.runtimeProfileJSON
            )
        #endif
    }

    func testNonPostedProjectionProducesCanonicalDocumentOrFailsClosedOnExtraFields() throws {
        XCTAssertEqual(
            try FoundationSmsExtractor.projectFlatExtraction(FlatSmsExtraction(decision: "none")),
            #"{"decision":"none"}"#
        )
        XCTAssertEqual(
            try FoundationSmsExtractor.projectFlatExtraction(FlatSmsExtraction(decision: "abstain")),
            #"{"decision":"abstain"}"#
        )

        XCTAssertThrowsError(
            try FoundationSmsExtractor.projectFlatExtraction(
                FlatSmsExtraction(decision: "none", amountValue: "100.00")
            )
        ) { error in
            XCTAssertEqual(error as? SmsExtractorValidationError, .nonPostedExtraFields)
        }

        XCTAssertThrowsError(
            try FoundationSmsExtractor.projectFlatExtraction(
                FlatSmsExtraction(decision: "abstain", amountStart: 1)
            )
        ) { error in
            XCTAssertEqual(error as? SmsExtractorValidationError, .nonPostedExtraFields)
        }

        XCTAssertThrowsError(
            try FoundationSmsExtractor.projectFlatExtraction(
                FlatSmsExtraction(decision: "posted_extra")
            )
        ) { error in
            XCTAssertEqual(error as? SmsExtractorValidationError, .unknownDecision)
        }
    }

    func testIncompleteResponseSkipsFlatProjectionAndReportsIncompleteCompletion() throws {
        var projectionAttempted = false
        let incomplete = try SmsFlatExtractionProjector.makeSelectorResponse(
            isComplete: false,
            requestJSON: #"{"contract":"pocketfinancer.alert-extractor-input/2"}"#
        ) {
            projectionAttempted = true
            return FlatSmsExtraction(decision: "invalid_truncated_decision", amountValue: "500")
        }
        XCTAssertFalse(projectionAttempted)
        XCTAssertEqual(incomplete.completion, "incomplete")
        XCTAssertEqual(incomplete.rawOutput, "")
        XCTAssertEqual(incomplete.runtimeProfileJSON, SmsFlatExtractionProjector.runtimeProfileJSON)

        let complete = try SmsFlatExtractionProjector.makeSelectorResponse(
            isComplete: true,
            requestJSON: #"{"contract":"pocketfinancer.alert-extractor-input/2"}"#
        ) {
            FlatSmsExtraction(decision: "none")
        }
        XCTAssertEqual(complete.completion, "complete")
        XCTAssertEqual(complete.rawOutput, #"{"decision":"none"}"#)

        XCTAssertThrowsError(
            try SmsFlatExtractionProjector.makeSelectorResponse(
                isComplete: true,
                requestJSON: #"{}"#
            ) {
                FlatSmsExtraction(decision: "none", amountValue: "100.00")
            }
        ) { error in
            XCTAssertEqual(error as? SmsExtractorValidationError, .nonPostedExtraFields)
        }
    }

    func testPostedFlatProjectionMatchesValidatorWithAndWithoutCounterparty() throws {
        let source = "HDFC Bank: Rs.500.00 debited from a/c XXXXXX0000 at Demo Store."
        let withCounterparty = try TestFixtures.strictPostedOutput(for: source)
        let validated = try SmsExtractorValidator().validate(
            rawOutput: withCounterparty,
            source: source,
            primaryCurrency: "INR"
        )
        XCTAssertEqual(validated.decision, .posted)
        XCTAssertEqual(validated.transaction?.minorUnits, 50_000)
        XCTAssertEqual(validated.transaction?.currency, "INR")
        XCTAssertEqual(validated.transaction?.direction, .debit)
        XCTAssertEqual(validated.transaction?.accountReference, "0000")
        XCTAssertEqual(validated.transaction?.counterparty, "demo store")

        let withoutCounterparty = try TestFixtures.strictPostedOutput(
            for: source,
            counterpartyText: nil
        )
        XCTAssertTrue(withoutCounterparty.contains(#""counterparty":null"#))
        let validatedNull = try SmsExtractorValidator().validate(
            rawOutput: withoutCounterparty,
            source: source,
            primaryCurrency: "INR"
        )
        XCTAssertEqual(validatedNull.decision, .posted)
        XCTAssertNil(validatedNull.transaction?.counterparty)
    }

    func testPartialCounterpartyStrictFailureAndNonStrictEmptyValueReconciliation() throws {
        let source = "INR 500.00 debited from XX0000."
        func projected(
            counterpartyValue: String = "",
            counterpartyStart: Int,
            counterpartyEnd: Int,
            counterpartyText: String = "XX0000"
        ) throws -> String {
            try FoundationSmsExtractor.projectFlatExtraction(
                FlatSmsExtraction(
                    decision: "posted",
                    amountValue: "500.00",
                    amountCurrency: "INR",
                    amountStart: 0,
                    amountEnd: 10,
                    amountText: "INR 500.00",
                    directionValue: "debit",
                    directionStart: 11,
                    directionEnd: 18,
                    directionText: "debited",
                    accountReference: "XX0000",
                    accountStart: 24,
                    accountEnd: 30,
                    accountText: "XX0000",
                    counterpartyValue: counterpartyValue,
                    counterpartyStart: counterpartyStart,
                    counterpartyEnd: counterpartyEnd,
                    counterpartyText: counterpartyText
                )
            )
        }

        let emptyValueOutOfBoundsRaw = try projected(counterpartyStart: 0, counterpartyEnd: 0)
        XCTAssertThrowsError(
            try SmsExtractorValidator().validate(
                rawOutput: emptyValueOutOfBoundsRaw,
                source: source,
                primaryCurrency: "INR",
                strictSpanCoordinates: true
            )
        ) { error in
            XCTAssertEqual(error as? SmsExtractorValidationError, .counterpartyInvalid)
        }

        let nonEmptyOutOfBoundsRaw = try projected(
            counterpartyValue: "XX0000",
            counterpartyStart: 0,
            counterpartyEnd: 0
        )
        XCTAssertThrowsError(
            try SmsExtractorValidator().validate(
                rawOutput: nonEmptyOutOfBoundsRaw,
                source: source,
                primaryCurrency: "INR",
                strictSpanCoordinates: true
            )
        ) { error in
            XCTAssertEqual(error as? SmsExtractorValidationError, .evidenceOutOfBounds)
        }

        // With default non-strict reconciliation, empty counterparty.value is treated as absent.
        let reconciled = try SmsExtractorValidator().validate(
            rawOutput: emptyValueOutOfBoundsRaw,
            source: source,
            primaryCurrency: "INR"
        )
        XCTAssertNil(reconciled.transaction?.counterparty)
        XCTAssertNil(reconciled.transaction?.counterpartySpan)

        let strictInvalidValueRaw = try projected(counterpartyStart: 24, counterpartyEnd: 30)
        XCTAssertThrowsError(
            try SmsExtractorValidator().validate(
                rawOutput: strictInvalidValueRaw,
                source: source,
                primaryCurrency: "INR",
                strictSpanCoordinates: true
            )
        ) { error in
            XCTAssertEqual(error as? SmsExtractorValidationError, .counterpartyInvalid)
        }
    }

    func testParserAndValidationErrorsExposeDistinctSafeCodesAndRetryability() {
        let retryable: [(TransactionParserError, String)] = [
            (.modelUnavailable(.appleIntelligenceNotEnabled), "model_appleIntelligenceNotEnabled"),
            (.modelUnavailable(.modelNotReady), "model_modelNotReady"),
            (.modelUnavailable(.unknown), "model_unknown"),
            (.timedOut, "model_timed_out"),
            (.cancelled, "model_cancelled"),
            (.assetsUnavailable, "model_assets_unavailable"),
            (.rateLimited, "model_rate_limited"),
            (.concurrentRequests, "model_concurrent_requests"),
        ]
        for (error, code) in retryable {
            XCTAssertTrue(error.isRetryable, code)
            XCTAssertEqual(error.safeCode, code)
        }

        let nonRetryable: [(TransactionParserError, String)] = [
            (.modelUnavailable(.deviceNotEligible), "model_deviceNotEligible"),
            (.unsupportedLanguageOrLocale, "model_unsupported_language"),
            (.guardrailViolation, "model_guardrail_violation"),
            (.unsupportedGuide, "model_unsupported_guide"),
            (.decodingFailure, "model_decoding_failed"),
            (.modelRefused, "model_refused"),
            (.contextWindowExceeded, "model_context_window_exceeded"),
            (.generationFailed, "model_generation_failed"),
        ]
        for (error, code) in nonRetryable {
            XCTAssertFalse(error.isRetryable, code)
            XCTAssertEqual(error.safeCode, code)
        }

        let allValidationErrors: [SmsExtractorValidationError] = [
            .malformedJSON,
            .duplicateJSONKey,
            .extraContent,
            .outputNotObject,
            .decisionTypeInvalid,
            .unknownDecision,
            .nonPostedExtraFields,
            .missingAmount,
            .missingDirection,
            .missingAccount,
            .postedFieldSetInvalid,
            .amountInvalid,
            .currencyInvalid,
            .directionInvalid,
            .accountInvalid,
            .counterpartyInvalid,
            .evidenceInvalid,
            .evidenceOutOfBounds,
            .evidenceMismatch,
            .amountValueDisagreement,
            .outputTruncated,
        ]
        let codes = allValidationErrors.map(\.reasonCode)
        XCTAssertEqual(Set(codes).count, allValidationErrors.count)
    }
}
