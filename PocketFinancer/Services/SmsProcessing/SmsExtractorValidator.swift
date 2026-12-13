import CoreFoundation
import Foundation

nonisolated struct SmsExtractorValidator {
    static let rawOutputByteLimit = 16_384

    func validate(
        rawOutput: String,
        source: String,
        primaryCurrency: String,
        enabledProfiles: [String] = ["core-en", "india"],
        strictSpanCoordinates: Bool = false
    ) throws -> SmsExtractorResult {
        let object = try decodeStrictRootObject(rawOutput)
        guard let rawDecision = object["decision"] as? String else {
            throw SmsExtractorValidationError.decisionTypeInvalid
        }
        guard let decision = SmsExtractorDecision(rawValue: rawDecision) else {
            throw SmsExtractorValidationError.unknownDecision
        }
        if decision != .posted {
            guard Set(object.keys) == Set(["decision"]) else {
                throw SmsExtractorValidationError.nonPostedExtraFields
            }
            return SmsExtractorResult(decision: decision, transaction: nil)
        }
        let expected: Set<String> = ["decision", "amount", "direction", "account", "counterparty"]
        guard Set(object.keys) == expected else {
            if object["amount"] == nil { throw SmsExtractorValidationError.missingAmount }
            if object["direction"] == nil { throw SmsExtractorValidationError.missingDirection }
            if object["account"] == nil { throw SmsExtractorValidationError.missingAccount }
            throw SmsExtractorValidationError.postedFieldSetInvalid
        }
        let amount = try amount(
            object["amount"],
            source: source,
            primaryCurrency: primaryCurrency,
            enabledProfiles: enabledProfiles,
            strictSpanCoordinates: strictSpanCoordinates
        )
        let direction = try direction(
            object["direction"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        )
        let account = try account(
            object["account"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        )
        let counterparty = try counterparty(
            object["counterparty"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        )
        return SmsExtractorResult(
            decision: .posted,
            transaction: SmsExtractedTransaction(
                minorUnits: amount.minor,
                currency: amount.currency,
                direction: direction.value,
                accountReference: account.value,
                counterparty: counterparty.value,
                amountSpan: amount.span,
                directionSpan: direction.span,
                accountSpan: account.span,
                counterpartySpan: counterparty.span
            )
        )
    }

    /// Independently validates fields from one strict posted JSON document without
    /// repairing or accepting an invalid complete extraction.
    func collectGroundedFields(
        rawOutput: String,
        source: String,
        primaryCurrency: String,
        enabledProfiles: [String] = ["core-en", "india"],
        strictSpanCoordinates: Bool = false
    ) -> [SmsReviewPartialField] {
        guard
            let object = try? decodeStrictRootObject(rawOutput),
            (object["decision"] as? String) == "posted"
        else { return [] }

        var fields: [SmsReviewPartialField] = []
        if let partial = partialAmount(
            object["amount"],
            source: source,
            primaryCurrency: primaryCurrency,
            enabledProfiles: enabledProfiles,
            strictSpanCoordinates: strictSpanCoordinates
        ) {
            fields.append(partial)
        }
        if let partial = partialDirection(
            object["direction"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        ) {
            fields.append(partial)
        }
        if let partial = partialAccount(
            object["account"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        ) {
            fields.append(partial)
        }
        if let partial = partialCounterparty(
            object["counterparty"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        ) {
            fields.append(partial)
        }
        return fields
    }

    private func decodeStrictRootObject(_ rawOutput: String) throws -> [String: Any] {
        guard rawOutput.utf8.count <= Self.rawOutputByteLimit else {
            throw SmsExtractorValidationError.outputTruncated
        }
        guard !rawOutput.isEmpty, let data = rawOutput.data(using: .utf8) else {
            throw SmsExtractorValidationError.malformedJSON
        }
        try StrictExtractorJSON.validateOneDocument(rawOutput)
        let decoded: Any
        do {
            decoded = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw SmsExtractorValidationError.malformedJSON
        }
        guard let object = decoded as? [String: Any] else {
            throw SmsExtractorValidationError.outputNotObject
        }
        return object
    }

    private func partialAmount(
        _ raw: Any?,
        source: String,
        primaryCurrency: String,
        enabledProfiles: [String],
        strictSpanCoordinates: Bool
    ) -> SmsReviewPartialField? {
        guard let value = raw as? [String: Any],
            Set(value.keys) == Set(["value", "currency", "evidence"]),
            let declared = value["value"] as? String,
            !declared.isEmpty,
            let currency = value["currency"] as? String,
            !currency.isEmpty,
            let span = try? evidence(
                value["evidence"],
                source: source,
                strictSpanCoordinates: strictSpanCoordinates
            )
        else { return nil }

        let normalized: SmsPartialNormalizedValue? =
            if let validated = try? validateNormalizedAmount(
                declared: declared,
                currency: currency,
                span: span,
                primaryCurrency: primaryCurrency,
                enabledProfiles: enabledProfiles
            ) {
                .amount(SmsNormalizedAmountValue(minorUnits: validated.minor, currency: validated.currency))
            } else {
                nil
            }
        return SmsReviewPartialField(
            field: .amount,
            sourceSpan: span,
            normalizedValue: normalized,
            validationState: normalized == nil ? .groundedOnly : .valid,
            originatingStage: normalized == nil ? "extractor_validation" : "normalization",
            origin: .slm
        )
    }

    private func partialDirection(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) -> SmsReviewPartialField? {
        guard let value = raw as? [String: Any],
            Set(value.keys) == Set(["value", "evidence"]),
            let declared = value["value"] as? String,
            !declared.isEmpty,
            let span = try? evidence(
                value["evidence"],
                source: source,
                strictSpanCoordinates: strictSpanCoordinates
            )
        else { return nil }

        let normalized: SmsPartialNormalizedValue? =
            if let direction = SmsExtractorDirection(rawValue: declared),
                SmsExtractorNormalizer.directionGrounded(
                    direction: direction.rawValue,
                    text: span.text,
                    source: source
                )
            {
                .direction(direction)
            } else {
                nil
            }
        return SmsReviewPartialField(
            field: .direction,
            sourceSpan: span,
            normalizedValue: normalized,
            validationState: normalized == nil ? .groundedOnly : .valid,
            originatingStage: normalized == nil ? "extractor_validation" : "normalization",
            origin: .slm
        )
    }

    private func partialAccount(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) -> SmsReviewPartialField? {
        guard
            let (declared, span) = try? resolveAccountField(
                raw,
                source: source,
                strictSpanCoordinates: strictSpanCoordinates
            )
        else { return nil }

        let normalized: SmsPartialNormalizedValue? =
            if let normalizedAccount = SmsExtractorNormalizer.normalizeGroundedAccount(
                declared: declared,
                span: span,
                source: source
            ) {
                .account(normalizedAccount)
            } else {
                nil
            }
        return SmsReviewPartialField(
            field: .account,
            sourceSpan: span,
            normalizedValue: normalized,
            validationState: normalized == nil ? .groundedOnly : .valid,
            originatingStage: normalized == nil ? "extractor_validation" : "normalization",
            origin: .slm
        )
    }

    private func partialCounterparty(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) -> SmsReviewPartialField? {
        guard
            let (declared, span) = try? resolveCounterpartyField(
                raw,
                source: source,
                strictSpanCoordinates: strictSpanCoordinates
            )
        else { return nil }

        let normalized: SmsPartialNormalizedValue? =
            if let normalizedCounterparty = SmsExtractorNormalizer.normalizeCounterparty(span.text),
                SmsExtractorNormalizer.normalizeCounterparty(declared) == normalizedCounterparty
            {
                .counterparty(normalizedCounterparty)
            } else {
                nil
            }
        return SmsReviewPartialField(
            field: .counterparty,
            sourceSpan: span,
            normalizedValue: normalized,
            validationState: normalized == nil ? .groundedOnly : .valid,
            originatingStage: normalized == nil ? "extractor_validation" : "normalization",
            origin: .slm
        )
    }

    private func amount(
        _ raw: Any?,
        source: String,
        primaryCurrency: String,
        enabledProfiles: [String],
        strictSpanCoordinates: Bool
    ) throws -> (minor: Int64, currency: String, span: UnicodeScalarSpan) {
        guard let value = raw as? [String: Any],
            Set(value.keys) == Set(["value", "currency", "evidence"]),
            let declared = value["value"] as? String,
            let currency = value["currency"] as? String
        else { throw SmsExtractorValidationError.amountInvalid }
        let span = try evidence(
            value["evidence"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        )
        let validated = try validateNormalizedAmount(
            declared: declared,
            currency: currency,
            span: span,
            primaryCurrency: primaryCurrency,
            enabledProfiles: enabledProfiles
        )
        return (validated.minor, validated.currency, span)
    }

    private func validateNormalizedAmount(
        declared: String,
        currency: String,
        span: UnicodeScalarSpan,
        primaryCurrency: String,
        enabledProfiles: [String]
    ) throws -> (minor: Int64, currency: String) {
        guard currency == currency.uppercased(), CurrencyProfileRegistry.scales[currency] != nil else {
            throw SmsExtractorValidationError.currencyInvalid
        }
        let grounded = try SmsExtractorNormalizer.minorUnits(evidenceText: span.text, currency: currency)
        let declaredMinor = try SmsExtractorNormalizer.minorUnits(decimal: declared, currency: currency)
        guard grounded == declaredMinor else {
            throw SmsExtractorValidationError.amountValueDisagreement
        }
        try validateCurrencyGrounding(
            span.text,
            currency: currency,
            primaryCurrency: primaryCurrency,
            enabledProfiles: enabledProfiles
        )
        return (grounded, currency)
    }

    private static let profileExplicitMarkers: [String: [String: [String]]] = [
        "core-en": [
            "AUD": ["a$", "au$"],
            "BRL": ["r$"],
            "CAD": ["c$", "ca$"],
            "CHF": ["fr."],
            "EUR": ["€"],
            "GBP": ["£"],
            "HKD": ["hk$"],
            "ILS": ["₪"],
            "INR": ["₹"],
            "KRW": ["₩"],
            "MYR": ["rm"],
            "NZD": ["nz$"],
            "PHP": ["₱"],
            "PLN": ["zł"],
            "SGD": ["s$"],
            "THB": ["฿"],
            "TRY": ["₺"],
            "TWD": ["nt$"],
            "VND": ["₫"],
        ],
        "india": [
            "INR": ["₹", "rs", "rs.", "inr"]
        ],
    ]
    private static let dollarCurrencies: Set<String> = ["USD", "AUD", "CAD", "SGD", "HKD", "NZD", "MXN", "TWD"]
    private static let yenYuanCurrencies: Set<String> = ["JPY", "CNY"]
    private static let kronaCurrencies: Set<String> = ["SEK", "NOK", "DKK"]

    private static func markerPresent(in normalized: String, marker: String) -> Bool {
        let folded = SmsExtractorNormalizer.frozenCaseFold(
            marker.precomposedStringWithCompatibilityMapping
        )
        if !folded.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) {
            return normalized.contains(folded)
        }
        let pattern = #"(?<!\p{L})"# + NSRegularExpression.escapedPattern(for: folded) + #"(?!\p{L})"#
        return normalized.range(of: pattern, options: .regularExpression) != nil
    }

    private func validateCurrencyGrounding(
        _ evidence: String,
        currency: String,
        primaryCurrency: String,
        enabledProfiles: [String]
    ) throws {
        guard
            CurrencyProfileRegistry.scales[primaryCurrency] != nil,
            !enabledProfiles.isEmpty,
            enabledProfiles.allSatisfy({ ["core-en", "india"].contains($0) })
        else { throw SmsExtractorValidationError.currencyInvalid }
        let normalized = SmsExtractorNormalizer.frozenCaseFold(
            evidence.precomposedStringWithCompatibilityMapping
        )
        let codeRegex = try NSRegularExpression(pattern: #"\b[A-Za-z]{3}\b"#)
        let codeRange = NSRange(normalized.startIndex..., in: normalized)
        let isoCodes =
            (try? SmsContractAssets.currentISO4217CurrencyCodes())
            ?? Set(CurrencyProfileRegistry.scales.keys)
        let codes = Set(
            codeRegex.matches(in: normalized, range: codeRange).compactMap {
                Range($0.range, in: normalized).map { String(normalized[$0]).uppercased() }
            }.filter { isoCodes.contains($0) }
        )
        if !codes.isEmpty, codes != Set([currency]) {
            throw SmsExtractorValidationError.currencyInvalid
        }
        var markers = Set<String>()
        for profile in enabledProfiles {
            guard let currencyMap = Self.profileExplicitMarkers[profile] else { continue }
            for (code, profileMarkers) in currencyMap {
                if profileMarkers.contains(where: { Self.markerPresent(in: normalized, marker: $0) }) {
                    markers.insert(code)
                }
            }
        }
        if !markers.isEmpty, markers != Set([currency]) {
            throw SmsExtractorValidationError.currencyInvalid
        }
        if codes.isEmpty, markers.isEmpty {
            if normalized.contains("$") {
                let allowed = Self.dollarCurrencies.contains(primaryCurrency) ? primaryCurrency : "USD"
                if currency != allowed {
                    throw SmsExtractorValidationError.currencyInvalid
                }
                return
            }
            if normalized.contains("¥") {
                let allowed = Self.yenYuanCurrencies.contains(primaryCurrency) ? primaryCurrency : "JPY"
                if currency != allowed {
                    throw SmsExtractorValidationError.currencyInvalid
                }
                return
            }
            if normalized.range(of: #"(?<!\p{L})kr(?!\p{L})"#, options: .regularExpression) != nil {
                guard Self.kronaCurrencies.contains(primaryCurrency), currency == primaryCurrency else {
                    throw SmsExtractorValidationError.currencyInvalid
                }
                return
            }
            if currency != primaryCurrency {
                throw SmsExtractorValidationError.currencyInvalid
            }
        }
    }

    private func direction(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) throws -> (value: SmsExtractorDirection, span: UnicodeScalarSpan) {
        guard let value = raw as? [String: Any],
            Set(value.keys) == Set(["value", "evidence"]),
            let declared = value["value"] as? String,
            let direction = SmsExtractorDirection(rawValue: declared)
        else { throw SmsExtractorValidationError.directionInvalid }
        let span = try evidence(
            value["evidence"],
            source: source,
            strictSpanCoordinates: strictSpanCoordinates
        )
        guard
            SmsExtractorNormalizer.directionGrounded(
                direction: direction.rawValue,
                text: span.text,
                source: source
            )
        else {
            throw SmsExtractorValidationError.directionInvalid
        }
        return (direction, span)
    }

    private func account(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) throws -> (value: String?, span: UnicodeScalarSpan?) {
        guard
            let (declared, span) = try resolveAccountField(
                raw,
                source: source,
                strictSpanCoordinates: strictSpanCoordinates
            )
        else { return (nil, nil) }
        guard
            let normalized = SmsExtractorNormalizer.normalizeGroundedAccount(
                declared: declared,
                span: span,
                source: source
            )
        else { throw SmsExtractorValidationError.accountInvalid }
        return (normalized, span)
    }

    private func counterparty(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) throws -> (value: String?, span: UnicodeScalarSpan?) {
        guard
            let (declared, span) = try resolveCounterpartyField(
                raw,
                source: source,
                strictSpanCoordinates: strictSpanCoordinates
            )
        else { return (nil, nil) }
        guard let normalized = SmsExtractorNormalizer.normalizeCounterparty(span.text),
            SmsExtractorNormalizer.normalizeCounterparty(declared) == normalized
        else { throw SmsExtractorValidationError.counterpartyInvalid }
        return (normalized, span)
    }

    private func reconcileAccountSpan(
        accountReference: String,
        startScalar: Int,
        endScalar: Int,
        source: String
    ) -> UnicodeScalarSpan? {
        guard let normalizedReference = SmsExtractorNormalizer.normalizeAccount(accountReference) else {
            return nil
        }
        guard
            let reconciled = try? UnicodeScalarSpan(
                source: source,
                startScalar: startScalar,
                endScalar: endScalar,
                text: accountReference,
                strictCoordinates: false
            )
        else { return nil }
        guard SmsExtractorNormalizer.normalizeAccount(reconciled.text) == normalizedReference else {
            return nil
        }
        return reconciled
    }

    private func resolveAccountField(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) throws -> (declared: String, span: UnicodeScalarSpan)? {
        guard let raw, !(raw is NSNull) else { return nil }
        guard let value = raw as? [String: Any],
            Set(value.keys) == Set(["reference", "evidence"]),
            let declared = value["reference"] as? String,
            !declared.isEmpty
        else { throw SmsExtractorValidationError.accountInvalid }
        if strictSpanCoordinates {
            let span = try evidence(
                value["evidence"],
                source: source,
                strictSpanCoordinates: true
            )
            return (declared, span)
        }
        let parsed = try validateEvidenceShape(value["evidence"])
        if parsed.text.isEmpty {
            if let reconciled = reconcileAccountSpan(
                accountReference: declared,
                startScalar: parsed.start,
                endScalar: parsed.end,
                source: source
            ) {
                return (declared, reconciled)
            }
            throw SmsExtractorValidationError.evidenceMismatch
        }
        let span: UnicodeScalarSpan
        do {
            span = try UnicodeScalarSpan(
                source: source,
                startScalar: parsed.start,
                endScalar: parsed.end,
                text: parsed.text,
                strictCoordinates: false
            )
        } catch SmsExtractorValidationError.evidenceMismatch {
            if SmsExtractorNormalizer.normalizeAccount(parsed.text) == nil,
                let reconciled = reconcileAccountSpan(
                    accountReference: declared,
                    startScalar: parsed.start,
                    endScalar: parsed.end,
                    source: source
                )
            {
                return (declared, reconciled)
            }
            throw SmsExtractorValidationError.evidenceMismatch
        }
        if SmsExtractorNormalizer.normalizeAccount(span.text) == nil,
            let reconciled = reconcileAccountSpan(
                accountReference: declared,
                startScalar: parsed.start,
                endScalar: parsed.end,
                source: source
            )
        {
            return (declared, reconciled)
        }
        return (declared, span)
    }

    private func resolveCounterpartyField(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) throws -> (declared: String, span: UnicodeScalarSpan)? {
        guard let raw, !(raw is NSNull) else { return nil }
        guard let value = raw as? [String: Any],
            Set(value.keys) == Set(["value", "evidence"]),
            let declared = value["value"] as? String
        else { throw SmsExtractorValidationError.counterpartyInvalid }
        if strictSpanCoordinates {
            guard !declared.isEmpty else {
                throw SmsExtractorValidationError.counterpartyInvalid
            }
            let span = try evidence(
                value["evidence"],
                source: source,
                strictSpanCoordinates: true
            )
            return (declared, span)
        }
        let parsed = try validateEvidenceShape(value["evidence"])
        if declared.isEmpty {
            return nil
        }
        let normalizedDeclared = SmsExtractorNormalizer.normalizeCounterparty(declared)
        if parsed.text.isEmpty {
            throw SmsExtractorValidationError.evidenceMismatch
        }
        let span: UnicodeScalarSpan
        do {
            span = try UnicodeScalarSpan(
                source: source,
                startScalar: parsed.start,
                endScalar: parsed.end,
                text: parsed.text,
                strictCoordinates: false
            )
        } catch SmsExtractorValidationError.evidenceMismatch {
            if normalizedDeclared != nil,
                !UnicodeScalarSpan.findFlexibleOccurrences(
                    in: parsed.text,
                    matching: declared
                ).isEmpty
            {
                let reconciled = try UnicodeScalarSpan(
                    source: source,
                    startScalar: parsed.start,
                    endScalar: parsed.end,
                    text: declared,
                    strictCoordinates: false
                )
                return (declared, reconciled)
            }
            throw SmsExtractorValidationError.evidenceMismatch
        }
        let normalizedSpan = SmsExtractorNormalizer.normalizeCounterparty(span.text)
        if let normalizedSpan, normalizedDeclared == normalizedSpan {
            return (declared, span)
        }
        if normalizedDeclared != nil,
            let firstMatch = UnicodeScalarSpan.findFlexibleOccurrences(
                in: span.text,
                matching: declared
            ).first
        {
            let tightStart = span.startScalar + firstMatch.start
            let tightEnd = span.startScalar + firstMatch.end
            let sourceScalars = Array(source.unicodeScalars)
            let tightText = String(String.UnicodeScalarView(sourceScalars[tightStart..<tightEnd]))
            let tightenedSpan = try UnicodeScalarSpan(
                source: source,
                startScalar: tightStart,
                endScalar: tightEnd,
                text: tightText,
                strictCoordinates: true
            )
            return (declared, tightenedSpan)
        }
        return (declared, span)
    }

    private func validateEvidenceShape(
        _ raw: Any?
    ) throws -> (start: Int, end: Int, text: String) {
        guard let object = raw as? [String: Any],
            Set(object.keys) == Set(["start_scalar", "end_scalar", "text"])
        else { throw SmsExtractorValidationError.evidenceInvalid }
        guard let start = exactInteger(object["start_scalar"]),
            let end = exactInteger(object["end_scalar"])
        else { throw SmsExtractorValidationError.evidenceOutOfBounds }
        guard let text = object["text"] as? String else {
            throw SmsExtractorValidationError.evidenceMismatch
        }
        return (start, end, text)
    }

    private func evidence(
        _ raw: Any?,
        source: String,
        strictSpanCoordinates: Bool
    ) throws -> UnicodeScalarSpan {
        let parsed = try validateEvidenceShape(raw)
        return try UnicodeScalarSpan(
            source: source,
            startScalar: parsed.start,
            endScalar: parsed.end,
            text: parsed.text,
            strictCoordinates: strictSpanCoordinates
        )
    }

    private func exactInteger(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber,
            CFGetTypeID(number) != CFBooleanGetTypeID()
        else { return nil }
        let value = number.doubleValue
        guard value.isFinite,
            value.rounded(.towardZero) == value,
            value >= Double(Int.min),
            value < Double(Int.max)
        else { return nil }
        return Int(value)
    }
}

/// JSONSerialization deliberately accepts duplicate keys; reject them before decoding.
nonisolated private enum StrictExtractorJSON {
    static func validateOneDocument(_ input: String) throws {
        var scanner = Scanner(Array(input.utf8))
        try scanner.value()
        scanner.space()
        guard scanner.atEnd else { throw SmsExtractorValidationError.extraContent }
    }

    private struct Scanner {
        let bytes: [UInt8]
        var index = 0

        init(_ bytes: [UInt8]) { self.bytes = bytes }

        var atEnd: Bool { index == bytes.count }

        mutating func space() {
            while index < bytes.count && [9, 10, 13, 32].contains(bytes[index]) {
                index += 1
            }
        }

        mutating func value() throws {
            space()
            guard index < bytes.count else { throw SmsExtractorValidationError.malformedJSON }
            switch bytes[index] {
            case 123: try object()
            case 91: try array()
            case 34: _ = try string()
            case 116: try literal("true")
            case 102: try literal("false")
            case 110: try literal("null")
            case 45, 48...57: try number()
            default: throw SmsExtractorValidationError.malformedJSON
            }
        }

        mutating func object() throws {
            index += 1
            space()
            var keys = Set<String>()
            if consume(125) { return }
            while true {
                space()
                let key = try string()
                guard keys.insert(key).inserted else {
                    throw SmsExtractorValidationError.duplicateJSONKey
                }
                space()
                guard consume(58) else { throw SmsExtractorValidationError.malformedJSON }
                try value()
                space()
                if consume(125) { return }
                guard consume(44) else { throw SmsExtractorValidationError.malformedJSON }
            }
        }

        mutating func array() throws {
            index += 1
            space()
            if consume(93) { return }
            while true {
                try value()
                space()
                if consume(93) { return }
                guard consume(44) else { throw SmsExtractorValidationError.malformedJSON }
            }
        }

        mutating func string() throws -> String {
            guard consume(34) else { throw SmsExtractorValidationError.malformedJSON }
            let start = index - 1
            var escaped = false
            while index < bytes.count {
                let byte = bytes[index]
                index += 1
                if escaped {
                    escaped = false
                    continue
                }
                if byte == 92 {
                    escaped = true
                    continue
                }
                if byte == 34 {
                    let data = Data(bytes[start..<index])
                    guard let value = try? JSONDecoder().decode(String.self, from: data) else {
                        throw SmsExtractorValidationError.malformedJSON
                    }
                    return value
                }
                if byte < 32 { throw SmsExtractorValidationError.malformedJSON }
            }
            throw SmsExtractorValidationError.malformedJSON
        }

        mutating func literal(_ expected: String) throws {
            let expectedBytes = Array(expected.utf8)
            guard bytes[index...].starts(with: expectedBytes) else {
                throw SmsExtractorValidationError.malformedJSON
            }
            index += expectedBytes.count
        }

        mutating func number() throws {
            let start = index
            if consume(45) {}
            guard index < bytes.count else { throw SmsExtractorValidationError.malformedJSON }
            if !consume(48) {
                guard bytes[index] >= 49 && bytes[index] <= 57 else {
                    throw SmsExtractorValidationError.malformedJSON
                }
                while index < bytes.count && bytes[index] >= 48 && bytes[index] <= 57 {
                    index += 1
                }
            }
            if index < bytes.count && (bytes[index] == 46 || bytes[index] == 69 || bytes[index] == 101) {
                throw SmsExtractorValidationError.malformedJSON
            }
            guard index > start else { throw SmsExtractorValidationError.malformedJSON }
        }

        mutating func consume(_ byte: UInt8) -> Bool {
            guard index < bytes.count && bytes[index] == byte else { return false }
            index += 1
            return true
        }
    }
}
