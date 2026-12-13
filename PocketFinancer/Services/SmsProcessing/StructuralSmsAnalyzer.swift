import Foundation

struct StructuralSmsAnalyzer: Sendable {
    nonisolated func analyze(
        source: String,
        operation: SmsOperationSnapshot
    ) throws -> SmsAnalysis {
        try analyze(
            source: source,
            operationID: operation.operationID,
            configurationHash: operation.configurationHash,
            primaryCurrency: operation.configuration.currencyContext.primaryCurrency,
            enabledProfiles: operation.configuration.currencyContext.enabledProfileIDs,
            sourceTimestampEpochMilliseconds: operation.configuration.receivedTimestamp.epochMs,
            sourceTimestampProvenance: operation.configuration.receivedTimestamp.provenance
        )
    }

    private nonisolated func analyze(
        source: String,
        operationID: UUID,
        configurationHash: String,
        primaryCurrency: String,
        enabledProfiles: [String],
        sourceTimestampEpochMilliseconds: Int64?,
        sourceTimestampProvenance: String
    ) throws -> SmsAnalysis {
        let sourceHash = CanonicalJSON.sha256(source)
        let identity = [
            operationID.uuidString.lowercased(), sourceHash,
            configurationHash, "pocketfinancer.structural-alert-analyzer/3",
        ].joined(separator: "\0")
        let analysisID = String(CanonicalJSON.sha256(identity).prefix(24))
        let structuralView = SmsStructuralView(source)
        let clauses = StructuralClauseSegmenter.clauses(in: source)
        var candidates: [SmsCandidate] = []
        var cues: [SmsCue] = []
        var reasons = Set<String>()
        var blockedClauses = Set<String>()

        let cuePatterns: [(kind: String, reason: String, pattern: String)] = [
            (
                "failure", "non_posted_failure",
                #"\b(?:failed|declined|rejected|unsuccessful|could\s+not\s+be\s+processed)\b"#
            ),
            (
                "negation", "negated_movement",
                #"\b(?:not\s+(?:(?:been|be)\s+)?(?:debited|credited|charged|processed)|no\s+money\s+(?:was\s+)?(?:debited|credited))\b"#
            ),
            (
                "pending", "pending_event",
                #"\b(?:pending|processing|in\s+progress|(?:will|may|scheduled\s+to|set\s+to)\s+(?:be\s+)?(?:debited|credited|charged|paid))\b"#
            ),
            (
                "due", "amount_due",
                #"\b(?:amount\s+due|payment\s+due|minimum\s+due|due\s+date)\b"#
            ),
            (
                "request", "request_or_authorization",
                #"\b(?:collect\s+request|payment\s+request|approve|authorize|mandate\s+request)\b"#
            ),
            (
                "balance", "balance_information",
                #"\b(?:available|avail|avl|current|closing)\s+(?:a/?c\s+)?bal(?:ance)?\b"#
            ),
            (
                "promotion", "promotion",
                #"\b(?:offer|cashback\s+offer|discount|sale|apply\s+now|limited\s+time)\b"#
            ),
            (
                "administrative", "administrative",
                #"\b(?:statement\s+generated|kyc|profile\s+updated|nomination|registered)\b"#
            ),
            (
                "credential_otp", "credential_otp",
                #"\b(?:otp|one[- ]time\s+password|verification\s+code|login\s+code|passcode)\b"#
            ),
            (
                "expectation", "expected_refund_not_posted",
                #"\b(?:(?:refund|reversal)(?:\s+of\s+(?:[a-z]{3}\s+)?[\d,.]+)?\s+(?:is\s+|was\s+)?(?:expected|anticipated|promised)|(?:expect|expected|anticipate|anticipated)\s+(?:a\s+)?(?:refund|reversal)|(?:will|may|scheduled\s+to|set\s+to)\s+(?:be\s+)?(?:refunded|reversed))\b"#
            ),
            (
                "authorization_hold", "authorization_or_hold_not_posted",
                #"\b(?:authorization\s+hold|pre[- ]?authori[sz](?:ation|ed)?|(?:payment|charge|transaction|amount)\s+(?:is\s+|was\s+|has\s+been\s+)?authori[sz]ed|(?:temporary\s+)?hold\s+(?:of|for|on)|(?:payment|charge|transaction|amount)\s+(?:is\s+|was\s+|has\s+been\s+)?held)\b"#
            ),
        ]
        let blockingKinds = Set(["negation", "pending", "request", "expectation", "authorization_hold"])
        for item in cuePatterns {
            for evidence in matches(item.pattern, structuralView) {
                let clauseID =
                    StructuralClauseSegmenter.clauseID(
                        containing: evidence, clauses: clauses
                    ) ?? "cl_unknown"
                cues.append(cue(item.kind, item.reason, clauseID, evidence, analysisID))
                if blockingKinds.contains(item.kind), clauseID != "cl_unknown" {
                    let clause = clauseID
                    blockedClauses.insert(clause)
                }
                reasons.insert(item.reason)
            }
        }

        let allISOCodes = CurrencyProfileRegistry.scales.keys.sorted().joined(separator: "|")
        let moneyNumberExpr =
            #"(?:\d{1,3}(?:\.\d{3})+,\d{1,3}|\d{1,3}(?:[ \u00A0\u202F]\d{3})+(?:[.,]\d{1,3})?|\d{1,3}(?:,\d{2})+,\d{3}|\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d{1,3})?"#
        let markerPattern =
            #"(?:AU\$|CA\$|HK\$|NZ\$|NT\$|A\$|C\$|S\$|R\$|Rs\.?|INR|Fr\.?|RM|₹|€|£|¥|₪|₩|₱|฿|₺|₫|zł|\$|kr)"#
        let moneyPattern =
            #"(?<![A-Za-z])(?:(?<code>"# + allISOCodes + #")|(?<marker>"# + markerPattern
            + #"))\s*[:.-]?\s*(?<number>"# + moneyNumberExpr + #")"#
        let regexMatches = structuralView.matches(moneyPattern)
        for match in regexMatches {
            guard
                let evidence = match.evidence(),
                let rawNumber = match.normalizedGroup("number")
            else { continue }
            let explicitCode = match.normalizedGroup("code")
            let rawMarker = match.normalizedGroup("marker")
            let currency =
                explicitCode?.uppercased()
                ?? CurrencyProfileRegistry.detectCurrencyCode(
                    in: rawMarker ?? evidence.text,
                    primaryCurrency: primaryCurrency
                )
            guard
                let currency,
                let scale = CurrencyProfileRegistry.scales[currency],
                let normalizedDecimal = CurrencyProfileRegistry.normalizeDecimalNumber(
                    rawNumber,
                    scale: scale
                ),
                let money = CurrencyProfileRegistry.parse(
                    number: normalizedDecimal,
                    currency: currency,
                    provenance: explicitCode == nil
                        ? "explicit_unambiguous_symbol_or_marker"
                        : "explicit_code"
                )
            else { continue }
            let value = [
                "currency": money.currency,
                "currency_provenance": money.provenance,
                "minor_units": String(money.minorUnits),
            ]
            candidates.append(candidate(.amount, evidence, value, analysisID, clauses))
        }

        let directionPatterns: [(String, String)] = [
            (#"\b(?:has\s+been\s+|was\s+|is\s+)?(?:debited|deducted|withdrawn|spent|paid|charged)\b"#, "debit"),
            (#"\b(?:has\s+been\s+|was\s+|is\s+)?(?:credited|deposited|received|refunded)\b"#, "credit"),
        ]
        for (pattern, direction) in directionPatterns {
            for evidence in matches(pattern, structuralView) {
                let clause = StructuralClauseSegmenter.clauseID(containing: evidence, clauses: clauses)
                guard clause.map({ !blockedClauses.contains($0) }) ?? true else { continue }
                candidates.append(
                    candidate(
                        .direction, evidence, ["direction": direction], analysisID, clauses
                    ))
            }
        }

        let accountPatterns: [(String, String)] = [
            (
                "bank_account",
                #"\b(?:a/?c|acct|account)\s*(?:no\.?\s*)?(?:ending\s*(?:in|with)?\s*)?(?<identifier>(?:[xX*•-]+\s*)?\d{3,8})\b"#
            ),
            (
                "card",
                #"\b(?:credit\s+|debit\s+)?card\s*(?:ending\s*(?:in|with)?\s*)?(?<identifier>(?:[xX*•-]+\s*)?\d{3,8})\b"#
            ),
            ("vpa", #"\b(?<identifier>[A-Z0-9._-]{2,}@[A-Z][A-Z0-9.-]{1,})\b"#),
        ]
        var nonVpaAccountSpans: [(start: Int, end: Int)] = []
        for (accountType, pattern) in accountPatterns {
            for (evidence, identifier) in namedMatches(
                pattern, group: "identifier", structuralView
            ) {
                if accountType == "bank_account" || accountType == "card" {
                    nonVpaAccountSpans.append((start: evidence.startCharacter, end: evidence.endCharacter))
                }
                candidates.append(
                    candidate(
                        .account, evidence,
                        ["identifier": identifier.text, "account_type": accountType],
                        analysisID, clauses
                    ))
            }
        }
        let counterpartyToken = #"[A-Z0-9](?:[A-Z0-9&._@*/-]*[A-Z0-9&_@*/-])?"#
        let counterpartyPattern =
            #"\b(?:at|to|from|by)\s+(?<name>"#
            + counterpartyToken
            + #"(?:\s+(?!(?:at|to|from|by)\s)"#
            + counterpartyToken
            + #"){0,4})"#
        let counterpartyStopMarker = try! NSRegularExpression(
            pattern:
                #"(?:\s|^)(?:"#
                + #"on\s+(?:\d{1,2}[/-]\d{1,2}(?:[/-]\d{2,4})?|\d{4}-\d{2}-\d{2}|"#
                + #"\d{1,2}[-\s](?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*(?:[-\s]\d{2,4})?)\b|"#
                + #"(?:ref(?:\s*(?:no\.?|id|#))?|rrn)\b|"#
                + #"by\s+upi\b)"#,
            options: [.caseInsensitive]
        )
        let stopWords: Set<String> = ["your", "the", "a", "an", "account", "card", "bank", "a/c", "acct"]
        let bankAccountGapCharacters: Set<Unicode.Scalar> = [" ", ",", ":", "-"]
        let sourceScalars = Array(source.unicodeScalars)
        for match in structuralView.matches(counterpartyPattern) {
            guard let wholeEvidence = match.evidence(),
                let nameEvidence = match.evidence(group: "name")
            else { continue }
            let start = nameEvidence.startCharacter
            var rawSpan = nameEvidence.text
            if let newlineIndex = rawSpan.unicodeScalars.firstIndex(where: { $0 == "\r" || $0 == "\n" }) {
                rawSpan = String(rawSpan.unicodeScalars[..<newlineIndex])
            }
            let stopRange = NSRange(rawSpan.startIndex..., in: rawSpan)
            if let stopMatch = counterpartyStopMarker.firstMatch(in: rawSpan, range: stopRange),
                let swiftRange = Range(stopMatch.range, in: rawSpan)
            {
                rawSpan = String(rawSpan[..<swiftRange.lowerBound])
            }
            var trimmedScalars = rawSpan.unicodeScalars[...]
            while let last = trimmedScalars.last, last.properties.isWhitespace {
                trimmedScalars = trimmedScalars.dropLast()
            }
            rawSpan = String(trimmedScalars)
            let end = start + rawSpan.unicodeScalars.count
            guard end > start else { continue }
            let words = SmsExtractorNormalizer.frozenCaseFold(
                rawSpan.precomposedStringWithCompatibilityMapping
            ).split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty, !words.allSatisfy({ stopWords.contains($0) }) else { continue }
            let trimmedRawFolded = SmsExtractorNormalizer.frozenCaseFold(
                rawSpan.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            let prefixText = String(
                String.UnicodeScalarView(sourceScalars[wholeEvidence.startCharacter..<start])
            )
            let prefixFolded = SmsExtractorNormalizer.frozenCaseFold(
                prefixText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            if trimmedRawFolded == "upi" && prefixFolded == "by" {
                continue
            }
            if nonVpaAccountSpans.contains(where: { start < $0.end && end > $0.start }) {
                continue
            }
            if words.last == "bank",
                nonVpaAccountSpans.contains(where: { accSpan in
                    accSpan.start >= end
                        && sourceScalars[end..<accSpan.start].allSatisfy {
                            bankAccountGapCharacters.contains($0)
                        }
                })
            {
                continue
            }
            guard let trimmedEvidence = scalarEvidence(source: source, startScalar: start, endScalar: end)
            else { continue }
            candidates.append(
                candidate(
                    .counterparty, trimmedEvidence, ["surface": rawSpan], analysisID, clauses
                ))
        }
        candidates.append(absence(.account, analysisID))
        candidates.append(absence(.counterparty, analysisID))

        let unique = Dictionary(grouping: candidates, by: \SmsCandidate.id)
        guard unique.values.allSatisfy({ $0.count == 1 }) else {
            throw SmsProcessingStoreError.configurationMismatch
        }
        let directionCount = candidates.filter { $0.kind == .direction }.count
        if candidates.contains(where: { $0.kind == .amount }) {
            reasons.insert("amount_candidate_present")
        }
        if directionCount > 0 { reasons.insert("completed_direction_candidate_present") }
        if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            reasons.insert("invalid_input")
        }
        let annotations = clauseAnnotations(
            structuralView: structuralView,
            clauses: clauses,
            candidates: candidates,
            cues: cues
        )
        let referenceIDs = extractReferenceIDs(structuralView: structuralView)
        let embeddedTimestamps = extractEmbeddedTimestamps(structuralView: structuralView)
        return SmsAnalysis(
            contract: "pocketfinancer.alert-analysis/3",
            analysisID: analysisID,
            configurationHash: configurationHash,
            sourceHash: sourceHash,
            source: source,
            clauses: clauses,
            candidates: candidates,
            cues: cues,
            reasonCodes: reasons.sorted(),
            completedEventCount: directionCount,
            profileID: enabledProfiles.joined(separator: "+"),
            primaryCurrency: primaryCurrency,
            normalizedStructuralFingerprint: CanonicalJSON.sha256(structuralView.normalized),
            currencyContextHash: currencyContextHash(
                primaryCurrency: primaryCurrency, enabledProfiles: enabledProfiles
            ),
            sourceTimestampEpochMilliseconds: sourceTimestampEpochMilliseconds,
            sourceTimestampProvenance: sourceTimestampProvenance,
            unicodeDatabaseVersion: "14.0.0",
            clauseAnnotations: annotations,
            referenceIDs: referenceIDs,
            embeddedTimestamps: embeddedTimestamps
        )
    }

    private nonisolated func extractReferenceIDs(structuralView: SmsStructuralView) -> [SmsReferenceID] {
        var items: [SmsReferenceID] = []
        var seen = Set<String>()
        let labeledPattern =
            #"\b(?<label>upi\s*ref(?:\s*no\.?)?|utr(?:\s*no\.?)?|rrn|"#
            + #"imps\s*ref(?:\s*no\.?)?|neft\s*ref(?:\s*no\.?)?|"#
            + #"txn\s*(?:id|no\.?|ref)|transaction\s*(?:id|ref|no\.?)|"#
            + #"ref(?:erence)?(?:\s*(?:no\.?|id|#))?)"#
            + #"\s*(?::|#|-|\bis\b)?\s*(?<value>[A-Z0-9]{6,32})\b"#
        for match in structuralView.matches(labeledPattern) {
            guard
                let valueEvidence = match.evidence(group: "value"),
                let label = match.normalizedGroup("label")
            else { continue }
            let rawValue = valueEvidence.text
            guard rawValue.unicodeScalars.contains(where: { CharacterSet.decimalDigits.contains($0) }) else {
                continue
            }
            let normalizedValue = rawValue.uppercased()
            let refType: String =
                if normalizedValue.count == 12,
                    normalizedValue.allSatisfy(\.isASCII),
                    normalizedValue.allSatisfy(\.isNumber)
                {
                    "utr_12d"
                } else if label.contains("rrn") {
                    "rrn"
                } else if label.contains("txn") || label.contains("transaction") {
                    "txn_id"
                } else {
                    "ref_no"
                }
            let key = "\(valueEvidence.startCharacter):\(valueEvidence.endCharacter):\(normalizedValue)"
            if seen.insert(key).inserted {
                items.append(SmsReferenceID(refType: refType, value: normalizedValue, evidence: valueEvidence))
            }
        }
        let slashUTRPattern = #"\b(?:upi|imps)\s*[/:]\s*(?<value>\d{12})\b"#
        for match in structuralView.matches(slashUTRPattern) {
            guard let valueEvidence = match.evidence(group: "value") else { continue }
            let normalizedValue = valueEvidence.text
            let key = "\(valueEvidence.startCharacter):\(valueEvidence.endCharacter):\(normalizedValue)"
            if seen.insert(key).inserted {
                items.append(SmsReferenceID(refType: "utr_12d", value: normalizedValue, evidence: valueEvidence))
            }
        }
        items.sort {
            if $0.evidence.startCharacter != $1.evidence.startCharacter {
                return $0.evidence.startCharacter < $1.evidence.startCharacter
            }
            return $0.evidence.endCharacter < $1.evidence.endCharacter
        }
        return items
    }

    private nonisolated func extractEmbeddedTimestamps(
        structuralView: SmsStructuralView
    ) -> [SmsEmbeddedTimestamp] {
        var items: [SmsEmbeddedTimestamp] = []
        var covered: [(start: Int, end: Int)] = []
        func appendItem(
            _ evidence: SmsEvidenceSpan,
            normalizedISO: String,
            epochMs: Int64?,
            precision: String
        ) {
            guard
                !covered.contains(where: {
                    evidence.startCharacter < $0.end && evidence.endCharacter > $0.start
                })
            else { return }
            covered.append((evidence.startCharacter, evidence.endCharacter))
            items.append(
                SmsEmbeddedTimestamp(
                    rawText: evidence.text,
                    normalizedISO: normalizedISO,
                    epochMs: epochMs,
                    precision: precision,
                    evidence: evidence
                )
            )
        }
        let monthMap: [String: Int] = [
            "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3,
            "apr": 4, "april": 4, "may": 5, "jun": 6, "june": 6, "jul": 7, "july": 7,
            "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
            "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
        ]
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime]

        let isoPattern =
            #"\b(?<y>\d{4})-(?<m>\d{2})-(?<d>\d{2})[T ](?<H>\d{2}):(?<M>\d{2})(?::(?<S>\d{2}))?(?<tz>Z|[+-]\d{2}:?\d{2})?\b"#
        for match in structuralView.matches(isoPattern) {
            guard let ev = match.evidence(),
                let year = match.normalizedGroup("y").flatMap(Int.init),
                let month = match.normalizedGroup("m").flatMap(Int.init),
                let day = match.normalizedGroup("d").flatMap(Int.init),
                let hour = match.normalizedGroup("H").flatMap(Int.init),
                let minute = match.normalizedGroup("M").flatMap(Int.init)
            else { continue }
            let second = match.normalizedGroup("S").flatMap(Int.init) ?? 0
            let tzString = match.normalizedGroup("tz")
            let tz: TimeZone = {
                guard let tzString, tzString.uppercased() != "Z" else {
                    return TimeZone(secondsFromGMT: 0)!
                }
                let compact = tzString.replacingOccurrences(of: ":", with: "")
                guard compact.count == 5,
                    let hours = Int(compact.dropFirst().prefix(2)),
                    let mins = Int(compact.dropFirst(3).prefix(2))
                else { return TimeZone(secondsFromGMT: 0)! }
                let sign = compact.hasPrefix("-") ? -1 : 1
                return TimeZone(secondsFromGMT: sign * (hours * 3600 + mins * 60))
                    ?? TimeZone(secondsFromGMT: 0)!
            }()
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            var comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
            comps.timeZone = tz
            guard comps.isValidDate(in: cal), let date = cal.date(from: comps) else { continue }
            let epochMs = Int64((date.timeIntervalSince1970 * 1_000).rounded(.towardZero))
            let fmt = ISO8601DateFormatter()
            fmt.timeZone = tz
            fmt.formatOptions = [.withInternetDateTime]
            appendItem(ev, normalizedISO: fmt.string(from: date), epochMs: epochMs, precision: "datetime")
        }

        let monGroup =
            #"(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"#
        let datetimePatterns = [
            #"\b(?<d>\d{1,2})[/-](?<m>\d{1,2})[/-](?<y>\d{2,4})(?:,?\s+|\s+at\s+)(?<H>\d{1,2}):(?<M>\d{2})(?::(?<S>\d{2}))?(?:\s*(?<ampm>am|pm))?\b"#,
            #"\b(?<d>\d{1,2})[-\s](?<mon>"# + monGroup
                + #")[-\s](?<y>\d{2,4})(?:,?\s+|\s+at\s+)(?<H>\d{1,2}):(?<M>\d{2})(?::(?<S>\d{2}))?(?:\s*(?<ampm>am|pm))?\b"#,
            #"\b(?<mon>"# + monGroup
                + #")\s+(?<d>\d{1,2}),\s*(?<y>\d{4})(?:,?\s+|\s+at\s+)(?<H>\d{1,2}):(?<M>\d{2})(?::(?<S>\d{2}))?(?:\s*(?<ampm>am|pm))?\b"#,
        ]
        for pattern in datetimePatterns {
            for match in structuralView.matches(pattern) {
                guard let ev = match.evidence(),
                    let yRaw = match.normalizedGroup("y"),
                    let yInt = Int(yRaw),
                    let day = match.normalizedGroup("d").flatMap(Int.init),
                    let rawHour = match.normalizedGroup("H").flatMap(Int.init),
                    let minute = match.normalizedGroup("M").flatMap(Int.init)
                else { continue }
                let year = yRaw.count == 2 ? (yInt < 70 ? 2000 + yInt : 1900 + yInt) : yInt
                let month =
                    match.normalizedGroup("mon").flatMap { monthMap[$0.lowercased()] }
                    ?? match.normalizedGroup("m").flatMap(Int.init)
                guard let month else { continue }
                let hour = Self.normalizedHour(rawHour, ampm: match.normalizedGroup("ampm"))
                let second = match.normalizedGroup("S").flatMap(Int.init) ?? 0
                guard let hour, (0...59).contains(minute), (0...59).contains(second) else { continue }
                let comps = DateComponents(
                    year: year, month: month, day: day, hour: hour, minute: minute, second: second
                )
                guard comps.isValidDate(in: utcCalendar), let date = utcCalendar.date(from: comps) else {
                    continue
                }
                let epochMs = Int64((date.timeIntervalSince1970 * 1_000).rounded(.towardZero))
                appendItem(ev, normalizedISO: isoFmt.string(from: date), epochMs: epochMs, precision: "datetime")
            }
        }

        let timeOnlyAt =
            #"(?:\b(?:at|time)\s*[: ]?|@\s*)(?<time>(?<H>\d{1,2}):(?<M>\d{2})(?::(?<S>\d{2}))?(?:\s*(?<ampm>am|pm))?)\b"#
        for match in structuralView.matches(timeOnlyAt) {
            guard let ev = match.evidence(group: "time"),
                let rawHour = match.normalizedGroup("H").flatMap(Int.init),
                let minute = match.normalizedGroup("M").flatMap(Int.init),
                let hour = Self.normalizedHour(rawHour, ampm: match.normalizedGroup("ampm"))
            else { continue }
            let second = match.normalizedGroup("S").flatMap(Int.init) ?? 0
            guard (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else {
                continue
            }
            appendItem(
                ev,
                normalizedISO: String(format: "%02d:%02d:%02d", hour, minute, second),
                epochMs: nil,
                precision: "time_only"
            )
        }

        let timeOnlyHMS = #"\b(?<H>\d{1,2}):(?<M>\d{2}):(?<S>\d{2})(?:\s*(?<ampm>am|pm))?\b"#
        for match in structuralView.matches(timeOnlyHMS) {
            guard let ev = match.evidence(),
                let rawHour = match.normalizedGroup("H").flatMap(Int.init),
                let minute = match.normalizedGroup("M").flatMap(Int.init),
                let second = match.normalizedGroup("S").flatMap(Int.init),
                let hour = Self.normalizedHour(rawHour, ampm: match.normalizedGroup("ampm")),
                (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second)
            else { continue }
            appendItem(
                ev,
                normalizedISO: String(format: "%02d:%02d:%02d", hour, minute, second),
                epochMs: nil,
                precision: "time_only"
            )
        }

        let datePatterns = [
            #"\b(?<y>\d{4})-(?<m>\d{2})-(?<d>\d{2})\b"#,
            #"\b(?<d>\d{1,2})[/-](?<m>\d{1,2})[/-](?<y>\d{2,4})\b"#,
            #"\b(?<d>\d{1,2})[-\s](?<mon>"# + monGroup + #")[-\s](?<y>\d{2,4})\b"#,
        ]
        for pattern in datePatterns {
            for match in structuralView.matches(pattern) {
                guard let ev = match.evidence(),
                    let yRaw = match.normalizedGroup("y"),
                    let yInt = Int(yRaw),
                    let d = match.normalizedGroup("d").flatMap(Int.init)
                else { continue }
                let year = yRaw.count == 2 ? (yInt < 70 ? 2000 + yInt : 1900 + yInt) : yInt
                let month =
                    match.normalizedGroup("mon").flatMap { monthMap[$0.lowercased()] }
                    ?? match.normalizedGroup("m").flatMap(Int.init)
                guard let month else { continue }
                let comps = DateComponents(year: year, month: month, day: d)
                guard comps.isValidDate(in: utcCalendar), utcCalendar.date(from: comps) != nil else {
                    continue
                }
                appendItem(
                    ev,
                    normalizedISO: String(format: "%04d-%02d-%02d", year, month, d),
                    epochMs: nil,
                    precision: "date_only"
                )
            }
        }

        items.sort {
            if $0.evidence.startCharacter != $1.evidence.startCharacter {
                return $0.evidence.startCharacter < $1.evidence.startCharacter
            }
            return $0.evidence.endCharacter < $1.evidence.endCharacter
        }
        return items
    }

    private nonisolated static func normalizedHour(_ hour: Int, ampm: String?) -> Int? {
        guard let ampm else { return hour }
        guard (1...12).contains(hour) else { return nil }
        if ampm.lowercased() == "am" {
            return hour == 12 ? 0 : hour
        }
        return hour == 12 ? 12 : hour + 12
    }

    private nonisolated func scalarEvidence(
        source: String,
        startScalar: Int,
        endScalar: Int
    ) -> SmsEvidenceSpan? {
        let scalars = source.unicodeScalars
        guard
            startScalar >= 0,
            endScalar > startScalar,
            let lower = scalars.index(
                scalars.startIndex,
                offsetBy: startScalar,
                limitedBy: scalars.endIndex
            ),
            let upper = scalars.index(
                scalars.startIndex,
                offsetBy: endScalar,
                limitedBy: scalars.endIndex
            )
        else { return nil }
        let startUTF8 = source.utf8.distance(from: source.utf8.startIndex, to: lower)
        let endUTF8 = source.utf8.distance(from: source.utf8.startIndex, to: upper)
        return SmsEvidenceSpan(
            startCharacter: startScalar,
            endCharacter: endScalar,
            startUTF8: startUTF8,
            endUTF8: endUTF8,
            text: String(scalars[lower..<upper])
        )
    }

    private nonisolated func matches(
        _ pattern: String, _ view: SmsStructuralView
    ) -> [SmsEvidenceSpan] {
        view.matches(pattern).compactMap { $0.evidence() }
    }

    private nonisolated func namedMatches(
        _ pattern: String,
        group: String,
        _ view: SmsStructuralView
    ) -> [(SmsEvidenceSpan, SmsEvidenceSpan)] {
        view.matches(pattern).compactMap { match in
            guard let whole = match.evidence(), let capture = match.evidence(group: group) else {
                return nil
            }
            return (whole, capture)
        }
    }

    private nonisolated func candidate(
        _ kind: SmsCandidateKind,
        _ evidence: SmsEvidenceSpan,
        _ value: [String: String],
        _ analysisID: String,
        _ clauses: [SmsClause]
    ) -> SmsCandidate {
        let span = "\(evidence.startCharacter):\(evidence.endCharacter)"
        let valueJSON = canonicalValue(value, kind: kind)
        let digest = String(
            CanonicalJSON.sha256(
                "\(analysisID)|\(kind.rawValue)|\(span)|\(valueJSON)"
            ).prefix(12))
        let prefix: String =
            switch kind {
            case .amount: "amt"
            case .direction: "dir"
            case .account: "acc"
            case .counterparty: "cp"
            }
        return SmsCandidate(
            id: "\(prefix)_\(digest)", kind: kind,
            clauseID: StructuralClauseSegmenter.clauseID(containing: evidence, clauses: clauses),
            evidence: evidence, explicitlyAbsent: false, value: value, context: []
        )
    }

    private nonisolated func absence(_ kind: SmsCandidateKind, _ analysisID: String) -> SmsCandidate {
        let value = ["state": "absent"]
        let digest = String(
            CanonicalJSON.sha256(
                "\(analysisID)|\(kind.rawValue)|absent|\(canonicalValue(value))"
            ).prefix(12))
        let prefix = kind == .account ? "acc" : "cp"
        return SmsCandidate(
            id: "\(prefix)_\(digest)", kind: kind, clauseID: nil, evidence: nil,
            explicitlyAbsent: true, value: value, context: ["explicit_absence"]
        )
    }

    private nonisolated func cue(
        _ kind: String,
        _ reasonCode: String,
        _ clauseID: String,
        _ evidence: SmsEvidenceSpan,
        _ analysisID: String
    ) -> SmsCue {
        let digest = String(
            CanonicalJSON.sha256(
                "\(analysisID)|cue|\(kind)|\(evidence.startCharacter)|\(evidence.endCharacter)"
            ).prefix(12)
        )
        return SmsCue(
            id: "q_\(digest)", kind: kind, clauseID: clauseID,
            evidence: evidence, reasonCode: reasonCode
        )
    }

    private nonisolated func clauseAnnotations(
        structuralView: SmsStructuralView,
        clauses: [SmsClause],
        candidates: [SmsCandidate],
        cues: [SmsCue]
    ) -> [SmsClauseAnnotation] {
        let stateByCue = [
            "failure": "failed", "negation": "failed", "pending": "pending",
            "due": "due", "request": "request", "expectation": "expectation",
            "authorization_hold": "authorization", "credential_otp": "security",
        ]
        let familyPatterns: [(String, String)] = [
            ("refund", #"\b(?:refund|refunded|reversal|reversed)\b"#),
            ("wallet", #"\bwallet\b"#),
            ("cash_withdrawal", #"\b(?:cash\s+withdrawal|withdrawn|atm)\b"#),
            ("cash_deposit", #"\b(?:cash\s+deposit|deposited)\b"#),
            ("fee_charge", #"\b(?:fee|fees|service\s+charge)\b"#),
            ("salary_income", #"\bsalary\b"#),
            ("upi_transfer", #"\b(?:upi|vpa)\b"#),
            ("bank_transfer", #"\b(?:transfer|imps|neft|rtgs|nach)\b"#),
            ("card_purchase", #"\b(?:card\s+purchase|purchase\s+on\s+(?:your\s+)?card)\b"#),
            ("merchant_payment", #"\b(?:merchant\s+payment|purchase|spent|paid)\b"#),
        ]
        var states = Dictionary(uniqueKeysWithValues: clauses.map { ($0.id, Set<String>()) })
        for cue in cues {
            if let state = stateByCue[cue.kind], states[cue.clauseID] != nil {
                states[cue.clauseID]?.insert(state)
            }
        }
        for candidate in candidates where candidate.kind == .direction {
            if let clauseID = candidate.clauseID { states[clauseID]?.insert("completed") }
        }
        var families = Dictionary(
            uniqueKeysWithValues: clauses.map { ($0.id, [SmsFinancialFamily]()) }
        )
        for (family, pattern) in familyPatterns {
            for evidence in matches(pattern, structuralView) {
                guard
                    let clauseID = StructuralClauseSegmenter.clauseID(
                        containing: evidence, clauses: clauses
                    )
                else { continue }
                families[clauseID]?.append(.init(family: family, evidence: evidence))
            }
        }
        return clauses.map { clause in
            SmsClauseAnnotation(
                clauseID: clause.id,
                states: (states[clause.id] ?? []).isEmpty
                    ? ["unknown"] : (states[clause.id] ?? []).sorted(),
                financialFamilies: families[clause.id] ?? []
            )
        }
    }

    private nonisolated func currencyContextHash(
        primaryCurrency: String,
        enabledProfiles: [String]
    ) -> String {
        let profiles = enabledProfiles.map {
            ["profile_id": $0, "revision": 1] as [String: Any]
        }
        let data = try! JSONSerialization.data(
            withJSONObject: [
                "primary_currency": primaryCurrency,
                "profiles": profiles,
            ],
            options: [.sortedKeys, .withoutEscapingSlashes]
        )
        return CanonicalJSON.sha256(String(decoding: data, as: UTF8.self))
    }

    private nonisolated func canonicalValue(
        _ value: [String: String], kind: SmsCandidateKind? = nil
    ) -> String {
        if kind == .amount,
            let currency = value["currency"],
            let provenance = value["currency_provenance"],
            let minorUnits = value["minor_units"]
        {
            let object: [String: Any] = [
                "currency": currency,
                "currency_provenance": provenance,
                "minor_units": Int64(minorUnits) as Any,
            ]
            let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            return asciiEscaped(String(decoding: data, as: UTF8.self))
        }
        let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        return asciiEscaped(String(decoding: data, as: UTF8.self))
    }

    private nonisolated func asciiEscaped(_ json: String) -> String {
        var output = ""
        for scalar in json.unicodeScalars {
            let value = scalar.value
            if value <= 0x7F {
                output.unicodeScalars.append(scalar)
            } else if value <= 0xFFFF {
                output += String(format: "\\u%04x", value)
            } else {
                let adjusted = value - 0x1_0000
                let high = 0xD800 + (adjusted >> 10)
                let low = 0xDC00 + (adjusted & 0x3FF)
                output += String(format: "\\u%04x\\u%04x", high, low)
            }
        }
        return output
    }
}
