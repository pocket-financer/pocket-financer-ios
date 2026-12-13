import Foundation

nonisolated enum CrossSourceSignal: String, Equatable, Codable, Sendable {
    case sameSourceDuplicate = "same_source_duplicate"
    case signal1UTR = "signal_1_utr_match"
    case signal2EmbeddedTimestamp = "signal_2_embedded_timestamp"
    case signal3TightWindow = "signal_3_tight_window"
    case signal4aCounterpartyCorroborated = "signal_4a_counterparty_corroborated"
    case signal4bAmbiguousDelayed = "signal_4b_ambiguous_delayed"
    case distinct
}

nonisolated struct CrossSourceLinkedSourceSummary: Equatable, Sendable {
    let sourceChannel: AlertSourceChannel
    let sourceApplication: String?
    let sender: String
    let receivedAt: Date
    let referenceIDs: [String]
    let embeddedTimestamp: Date?
}

nonisolated struct CrossSourceAccountSummary: Equatable, Sendable {
    let id: UUID
    let name: String
    let bank: String
    let resolutionKind: AccountResolutionKind
    let suffix: String?
}

nonisolated struct CrossSourceCandidate: Equatable, Sendable {
    let transactionID: UUID
    let sourceAlertID: UUID
    let amountMinorUnits: Int64
    let currencyCode: String
    let direction: TransactionDirection
    let counterparty: String
    let isEdited: Bool
    let occurredAt: Date
    let account: CrossSourceAccountSummary?
    let linkedSources: [CrossSourceLinkedSourceSummary]
    let summary: DuplicateWindowTransactionSummary
}

nonisolated struct CrossSourceIncomingEvent: Equatable, Sendable {
    let sourceAlertID: UUID
    let sourceChannel: AlertSourceChannel
    let sourceApplication: String?
    let sender: String
    let rawBody: String
    let receivedAt: Date
    let amountMinorUnits: Int64
    let currencyCode: String
    let direction: TransactionDirection
    let counterparty: String?
    let account: CrossSourceAccountSummary?
    let referenceIDs: [String]
    let embeddedTimestamp: Date?

    var effectiveEventTimestamp: Date {
        embeddedTimestamp ?? receivedAt
    }
}

nonisolated enum CrossSourceMergeDecision: Equatable, Sendable {
    case distinct
    case autoMerge(candidateID: UUID, signal: CrossSourceSignal)
    case reviewPossibleDuplicate(
        candidateIDs: [UUID],
        signal: CrossSourceSignal,
        isDelayedAmbiguous: Bool
    )
}

nonisolated enum CrossSourceMerger {
    static let sameSourceWindowSeconds: TimeInterval = 300
    static let tightWindowSeconds: TimeInterval = 300
    static let ambiguousReviewWindowSeconds: TimeInterval = 21_600
    static let extendedWindowSeconds: TimeInterval = 86_400
    static let embeddedMaxDeliveryLagSeconds: TimeInterval = 172_800
    static let utrWindowSeconds: TimeInterval = 604_800

    static func evaluate(
        incoming: CrossSourceIncomingEvent,
        candidates: [CrossSourceCandidate]
    ) -> CrossSourceMergeDecision {
        let normalizedCurrency = incoming.currencyCode.uppercased()
        let matchingFinancial = candidates.filter { candidate in
            candidate.sourceAlertID != incoming.sourceAlertID
                && candidate.amountMinorUnits == incoming.amountMinorUnits
                && candidate.currencyCode.uppercased() == normalizedCurrency
                && candidate.direction == incoming.direction
        }

        // 1. Never silently drop same-source / same-app repeats within the 5-minute window.
        let sameSourceMatches = matchingFinancial.filter { candidate in
            let compatible = areAccountsCompatible(
                incoming: incoming.account,
                candidate: candidate.account
            )
            guard compatible else { return false }
            return candidate.linkedSources.contains { linked in
                isSameSourceConnector(incoming: incoming, linked: linked)
                    && abs(linked.receivedAt.timeIntervalSince(incoming.receivedAt))
                        <= sameSourceWindowSeconds
            }
        }
        if !sameSourceMatches.isEmpty {
            let sortedIDs = sameSourceMatches.sorted {
                abs($0.occurredAt.timeIntervalSince(incoming.receivedAt))
                    < abs($1.occurredAt.timeIntervalSince(incoming.receivedAt))
            }.map(\.transactionID)
            return .reviewPossibleDuplicate(
                candidateIDs: sortedIDs,
                signal: .sameSourceDuplicate,
                isDelayedAmbiguous: false
            )
        }

        // 2. Cross-source candidates whose connector slot is still open.
        let sortedCrossCandidates =
            matchingFinancial
            .filter { candidate in
                !candidate.linkedSources.contains { linked in
                    isSameSourceConnector(incoming: incoming, linked: linked)
                }
            }
            .sorted { lhs, rhs in
                abs(lhs.occurredAt.timeIntervalSince(incoming.effectiveEventTimestamp))
                    < abs(rhs.occurredAt.timeIntervalSince(incoming.effectiveEventTimestamp))
            }

        var delayedAmbiguousCandidateIDs: [UUID] = []

        for candidate in sortedCrossCandidates {
            let deliveryGap = abs(candidate.occurredAt.timeIntervalSince(incoming.receivedAt))
            let compatible = areAccountsCompatible(
                incoming: incoming.account,
                candidate: candidate.account
            )
            guard compatible else { continue }

            let candidateRefs = Set(
                candidate.linkedSources.flatMap(\.referenceIDs).map { $0.uppercased() }
            )
            let incomingRefs = Set(incoming.referenceIDs.map { $0.uppercased() })

            // Signal 1: Both carry reference IDs / 12-digit UTRs.
            if !incomingRefs.isEmpty && !candidateRefs.isEmpty {
                if !incomingRefs.isDisjoint(with: candidateRefs) && deliveryGap <= utrWindowSeconds {
                    return .autoMerge(candidateID: candidate.transactionID, signal: .signal1UTR)
                }
                // Explicit disjoint UTRs represent distinct transactions.
                continue
            }

            // Signal 2: Embedded transaction timestamp in delayed SMS/email text.
            if let incomingEmbedded = incoming.embeddedTimestamp {
                let candidateEventTime =
                    candidate.linkedSources.compactMap(\.embeddedTimestamp).first
                    ?? candidate.occurredAt
                if abs(incomingEmbedded.timeIntervalSince(candidateEventTime)) <= tightWindowSeconds
                    && deliveryGap <= embeddedMaxDeliveryLagSeconds
                {
                    return .autoMerge(
                        candidateID: candidate.transactionID,
                        signal: .signal2EmbeddedTimestamp
                    )
                }
            } else if let candidateEmbedded = candidate.linkedSources.compactMap(\.embeddedTimestamp).first {
                if abs(incoming.receivedAt.timeIntervalSince(candidateEmbedded)) <= tightWindowSeconds
                    && deliveryGap <= embeddedMaxDeliveryLagSeconds
                {
                    return .autoMerge(
                        candidateID: candidate.transactionID,
                        signal: .signal2EmbeddedTimestamp
                    )
                }
            }

            // Signal 3: Tight delivery window (<= 5 minutes) & compatible account.
            if deliveryGap <= tightWindowSeconds {
                return .autoMerge(
                    candidateID: candidate.transactionID,
                    signal: .signal3TightWindow
                )
            }

            // Signal 4a: 5 min - 24 hours & counterparty tokens match & compatible account.
            if deliveryGap <= extendedWindowSeconds,
                counterpartiesMatch(incoming.counterparty, candidate.counterparty)
            {
                return .autoMerge(
                    candidateID: candidate.transactionID,
                    signal: .signal4aCounterpartyCorroborated
                )
            }

            // Signal 4b: 5 min - 6 hours & compatible account, counterparty differs/missing -> Review.
            if deliveryGap <= ambiguousReviewWindowSeconds {
                delayedAmbiguousCandidateIDs.append(candidate.transactionID)
            }
        }

        if !delayedAmbiguousCandidateIDs.isEmpty {
            return .reviewPossibleDuplicate(
                candidateIDs: delayedAmbiguousCandidateIDs,
                signal: .signal4bAmbiguousDelayed,
                isDelayedAmbiguous: true
            )
        }

        return .distinct
    }

    static func isSameSourceConnector(
        incoming: CrossSourceIncomingEvent,
        linked: CrossSourceLinkedSourceSummary
    ) -> Bool {
        guard incoming.sourceChannel == linked.sourceChannel else { return false }
        switch incoming.sourceChannel {
        case .appNotification, .emailNotification:
            let incomingApp = normalizeOriginToken(incoming.sourceApplication)
            let linkedApp = normalizeOriginToken(linked.sourceApplication)
            if !incomingApp.isEmpty || !linkedApp.isEmpty {
                return incomingApp == linkedApp
            }
            return normalizeOriginToken(incoming.sender) == normalizeOriginToken(linked.sender)
        case .sms:
            let incomingSender = normalizeOriginToken(incoming.sender)
            let linkedSender = normalizeOriginToken(linked.sender)
            if !incomingSender.isEmpty && !linkedSender.isEmpty {
                return incomingSender == linkedSender
            }
            return true
        case .walletTap, .manual:
            return true
        }
    }

    static func areAccountsCompatible(
        incoming: CrossSourceAccountSummary?,
        candidate: CrossSourceAccountSummary?
    ) -> Bool {
        guard let incoming, let candidate else { return true }
        if incoming.id == candidate.id { return true }

        let incomingRank = incoming.resolutionKind.precedenceRank
        let candidateRank = candidate.resolutionKind.precedenceRank

        if incomingRank >= 3 && candidateRank >= 3 {
            // Bank/card alerts can upgrade a VPA account (different resolution kind).
            if incoming.resolutionKind == .vpa || candidate.resolutionKind == .vpa,
                incoming.resolutionKind != candidate.resolutionKind
            {
                return true
            }
            let incSuffix = normalizedSuffix(incoming.suffix)
            let candSuffix = normalizedSuffix(candidate.suffix)
            if let incSuffix, let candSuffix {
                return incSuffix == candSuffix
            }
            return normalizeOriginToken(incoming.name) == normalizeOriginToken(candidate.name)
        }

        if incoming.resolutionKind == .paymentApp && candidate.resolutionKind == .paymentApp {
            return normalizeOriginToken(incoming.name) == normalizeOriginToken(candidate.name)
        }

        if incoming.resolutionKind == .walletPass && candidate.resolutionKind == .walletPass {
            return normalizeOriginToken(incoming.name) == normalizeOriginToken(candidate.name)
        }

        // Different tiers (e.g. payment_app <-> bank_account/card, wallet_pass <-> bank_account/card)
        return true
    }

    static func counterpartiesMatch(_ lhs: String?, _ rhs: String?) -> Bool {
        let lhsTokens = normalizedCounterpartyTokens(lhs)
        let rhsTokens = normalizedCounterpartyTokens(rhs)
        guard !lhsTokens.isEmpty, !rhsTokens.isEmpty else { return false }
        if !lhsTokens.isDisjoint(with: rhsTokens) {
            return true
        }
        let lhsJoined = lhsTokens.joined(separator: "")
        let rhsJoined = rhsTokens.joined(separator: "")
        return (lhsJoined.count >= 4 && rhsJoined.contains(lhsJoined))
            || (rhsJoined.count >= 4 && lhsJoined.contains(rhsJoined))
    }

    static func extractReferenceIDs(from text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var refs: [String] = []
        var seen = Set<String>()

        func appendRef(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard trimmed.count >= 6, !seen.contains(trimmed) else { return }
            seen.insert(trimmed)
            refs.append(trimmed)
        }

        let patterns = [
            #"(?i)\b(?:upi\s*ref(?:\s*no\.?)?|utr|rrn|ref(?:\s*(?:no\.?|id|#))?|txn(?:\s*id)?)\s*[:#-]?\s*([A-Z0-9]{6,22})\b"#,
            #"\b(\d{12})\b"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in regex.matches(in: text, range: range) where match.numberOfRanges > 1 {
                if let tokenRange = Range(match.range(at: 1), in: text) {
                    appendRef(String(text[tokenRange]))
                }
            }
        }
        return refs
    }

    static func extractEmbeddedTimestamp(
        from text: String,
        referenceDate: Date = .now,
        timeZone: TimeZone = .current
    ) -> Date? {
        guard !text.isEmpty else { return nil }
        let locale = Locale(identifier: "en_US_POSIX")
        let patterns: [(pattern: String, formats: [String])] = [
            (
                #"\b(\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(?::\d{2})?)\b"#,
                ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm"]
            ),
            (
                #"\b(\d{1,2}[-/]\d{1,2}[-/]\d{2,4}[,\s]+(?:at\s+)?\d{1,2}:\d{2}(?::\d{2})?(?:\s*[APap][Mm])?)\b"#,
                [
                    "dd-MM-yyyy HH:mm:ss", "dd-MM-yy HH:mm:ss", "dd/MM/yyyy HH:mm:ss", "dd/MM/yy HH:mm:ss",
                    "dd-MM-yyyy HH:mm", "dd-MM-yy HH:mm", "dd/MM/yyyy HH:mm", "dd/MM/yy HH:mm",
                    "dd-MM-yyyy, hh:mm a", "dd-MM-yy, hh:mm a", "dd/MM/yyyy, hh:mm a",
                    "dd-MM-yy 'at' HH:mm:ss", "dd-MM-yy 'at' HH:mm",
                ]
            ),
            (
                #"\b(\d{1,2}[-\s][A-Za-z]{3,9}[-\s]\d{2,4}[,\s]+(?:at\s+)?\d{1,2}:\d{2}(?::\d{2})?(?:\s*[APap][Mm])?)\b"#,
                [
                    "dd MMM yyyy, hh:mm a", "dd MMM yyyy HH:mm:ss", "dd MMM yyyy HH:mm",
                    "dd-MMM-yy HH:mm:ss", "dd-MMM-yy HH:mm", "dd MMM yy HH:mm",
                ]
            ),
        ]

        for entry in patterns {
            guard let regex = try? NSRegularExpression(pattern: entry.pattern) else { continue }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, range: range),
                match.numberOfRanges > 1,
                let tokenRange = Range(match.range(at: 1), in: text)
            {
                let rawDate = String(text[tokenRange])
                    .replacingOccurrences(of: " at ", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                for format in entry.formats {
                    let formatter = DateFormatter()
                    formatter.locale = locale
                    formatter.timeZone = timeZone
                    formatter.dateFormat = format
                    if let parsed = formatter.date(from: rawDate) {
                        return parsed
                    }
                }
            }
        }

        // Time-only fallback ("at 14:02" or "14:02:15"): anchor to referenceDate's calendar day.
        if let timeRegex = try? NSRegularExpression(
            pattern: #"(?i)\b(?:at\s+)?(\d{1,2}:\d{2}(?::\d{2})?(?:\s*[ap]m)?)\b"#
        ) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in timeRegex.matches(in: text, range: range) where match.numberOfRanges > 1 {
                guard let tokenRange = Range(match.range(at: 1), in: text) else { continue }
                let rawTime = String(text[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                for format in ["HH:mm:ss", "HH:mm", "hh:mm a", "h:mm a"] {
                    let formatter = DateFormatter()
                    formatter.locale = locale
                    formatter.timeZone = timeZone
                    formatter.dateFormat = format
                    if let timeOnly = formatter.date(from: rawTime) {
                        var calendar = Calendar(identifier: .gregorian)
                        calendar.timeZone = timeZone
                        let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: timeOnly)
                        var dayComponents = calendar.dateComponents([.year, .month, .day], from: referenceDate)
                        dayComponents.hour = timeComponents.hour
                        dayComponents.minute = timeComponents.minute
                        dayComponents.second = timeComponents.second
                        if let candidateDate = calendar.date(from: dayComponents) {
                            if candidateDate.timeIntervalSince(referenceDate) > 43_200 {
                                return calendar.date(byAdding: .day, value: -1, to: candidateDate)
                            }
                            return candidateDate
                        }
                    }
                }
            }
        }

        return nil
    }

    private static func normalizedCounterpartyTokens(_ value: String?) -> Set<String> {
        guard let value else { return [] }
        let normalized = SmsExtractorNormalizer.normalizeText(value)
        guard !normalized.isEmpty, normalized != "unspecified counterparty" else { return [] }
        let noise: Set<String> = [
            "unspecified", "counterparty", "merchant", "payment", "paid", "to", "at", "from",
            "via", "upi", "pos", "txn", "order", "purchase", "the", "inc", "ltd", "pvt",
        ]
        let tokens = normalized.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return Set(tokens.filter { $0.count >= 2 && !noise.contains($0) })
    }

    private static func normalizeOriginToken(_ value: String?) -> String {
        guard let value else { return "" }
        return SmsExtractorNormalizer.normalizeText(value)
    }

    private static func normalizedSuffix(_ suffix: String?) -> String? {
        guard let suffix else { return nil }
        let digits = suffix.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return String(digits.suffix(4))
    }
}
