import Foundation

nonisolated enum GroundedEditorMode: Equatable, Sendable {
    case review
    case edit
}

nonisolated enum GroundedEditorField: String, CaseIterable, Identifiable, Sendable {
    case merchant
    case amount
    case direction
    case account

    var id: String { rawValue }

    var title: String {
        switch self {
        case .merchant:
            "Merchant"
        case .amount:
            "Amount"
        case .direction:
            "Direction"
        case .account:
            "Account"
        }
    }

    var emptyPlaceholder: String {
        switch self {
        case .merchant:
            "Tap words"
        case .amount:
            "Tap word"
        case .direction:
            "Tap or set"
        case .account:
            "Tap word"
        }
    }
}

nonisolated struct GroundedWordToken: Equatable, Identifiable, Sendable {
    let index: Int
    let text: String
    let span: UnicodeScalarSpan

    var id: Int { index }
}

nonisolated enum GroundedWordTokenizer {
    static func tokenize(_ source: String) -> [GroundedWordToken] {
        guard !source.isEmpty else { return [] }
        let scalars = source.unicodeScalars
        var tokens: [GroundedWordToken] = []
        var cursor = scalars.startIndex
        var offset = 0
        var tokenIndex = 0

        while cursor < scalars.endIndex {
            while cursor < scalars.endIndex && CharacterSet.whitespacesAndNewlines.contains(scalars[cursor]) {
                cursor = scalars.index(after: cursor)
                offset += 1
            }
            guard cursor < scalars.endIndex else { break }

            let startIndex = cursor
            let startScalar = offset
            while cursor < scalars.endIndex && !CharacterSet.whitespacesAndNewlines.contains(scalars[cursor]) {
                cursor = scalars.index(after: cursor)
                offset += 1
            }
            let text = String(scalars[startIndex..<cursor])
            if let span = try? UnicodeScalarSpan(
                source: source,
                startScalar: startScalar,
                endScalar: offset,
                text: text
            ) {
                tokens.append(GroundedWordToken(index: tokenIndex, text: text, span: span))
                tokenIndex += 1
            }
        }

        return tokens
    }

    static func inferDirection(from word: String) -> TransactionDirection? {
        if let supported = SmsExtractorNormalizer.supportedDirections(for: word).first {
            return TransactionDirection(rawValue: supported)
        }
        let cleaned = word.lowercased().filter(\.isLetter)
        if ["credited", "credit", "received", "refund", "refunded", "deposited", "cashback", "cr"].contains(cleaned) {
            return .credit
        }
        if [
            "debited", "debit", "spent", "sent", "paid", "withdrawn", "purchase", "deducted", "dr",
        ].contains(cleaned) {
            return .debit
        }
        return nil
    }
}

nonisolated struct GroundedEditorDraft: Equatable, Sendable {
    let mode: GroundedEditorMode
    let sourceText: String
    let tokens: [GroundedWordToken]

    var activeField: GroundedEditorField = .merchant
    var merchantTokenIndices: [Int] = []
    var amountTokenIndex: Int?
    var directionTokenIndex: Int?
    var accountTokenIndex: Int?

    var direction: TransactionDirection?
    var currencyCode: String
    var customMerchant: String = ""
    var customAmountText: String = ""
    var selectedAccountID: UUID?
    var createNewAccount = false
    var newAccountName = ""
    var newAccountBank = ""
    var newAccountKind: AccountKind = .card
    var newAccountSuffix = ""
    var isManualFallbackExpanded: Bool
    var lastAssignmentError: String?

    var hasSourceTokens: Bool { !tokens.isEmpty }

    var resolvedMerchant: String {
        let trimmedCustom = customMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            return trimmedCustom
        }
        return merchantTokenIndices.map { tokens[$0].text }.joined(separator: " ")
    }

    var resolvedAmountMinorUnits: Int64? {
        let trimmedAmount = customAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAmount.isEmpty {
            if let parsed = CurrencyFormatter.minorUnits(fromMajorUnitText: trimmedAmount, currencyCode: currencyCode) {
                return parsed
            }
            if let parsedEvidence = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: trimmedAmount,
                currency: currencyCode
            ),
                parsedEvidence > 0
            {
                return parsedEvidence
            }
        }
        if let amountTokenIndex,
            let parsed = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: tokens[amountTokenIndex].text,
                currency: currencyCode
            ),
            parsed > 0
        {
            return parsed
        }
        return nil
    }

    var amountSpan: UnicodeScalarSpan? {
        guard let amountTokenIndex else { return nil }
        let tokenSpan = tokens[amountTokenIndex].span
        guard
            let tokenMinor = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: tokenSpan.text,
                currency: currencyCode
            ),
            tokenMinor > 0
        else { return nil }
        if let resolved = resolvedAmountMinorUnits, resolved != tokenMinor {
            return nil
        }
        return tokenSpan
    }

    var directionSpan: UnicodeScalarSpan? {
        guard let directionTokenIndex, let direction else { return nil }
        let tokenSpan = tokens[directionTokenIndex].span
        guard SmsExtractorNormalizer.isDirectionGrounded(direction.rawValue, in: tokenSpan.text) else {
            return nil
        }
        return tokenSpan
    }

    var accountSpan: UnicodeScalarSpan? {
        guard let accountTokenIndex else { return nil }
        return tokens[accountTokenIndex].span
    }

    var accountReference: String? {
        guard let accountSpan else { return nil }
        return SmsExtractorNormalizer.normalizeAccount(accountSpan.text)
    }

    var merchantSpan: UnicodeScalarSpan? {
        guard !merchantTokenIndices.isEmpty else { return nil }
        let sorted = merchantTokenIndices.sorted()
        guard let first = sorted.first, let last = sorted.last else { return nil }
        let startScalar = tokens[first].span.startScalar
        let endScalar = tokens[last].span.endScalar
        let scalars = sourceText.unicodeScalars
        guard
            let lower = scalars.index(scalars.startIndex, offsetBy: startScalar, limitedBy: scalars.endIndex),
            let upper = scalars.index(scalars.startIndex, offsetBy: endScalar, limitedBy: scalars.endIndex),
            lower < upper
        else { return nil }
        let sliceText = String(scalars[lower..<upper])
        let joinedTokens = sorted.map { tokens[$0].text }.joined(separator: " ")
        let normalizedSlice = SmsExtractorNormalizer.normalizeCounterparty(sliceText)
        let normalizedJoined = SmsExtractorNormalizer.normalizeCounterparty(joinedTokens)
        let trimmedCustom = customMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            normalizedSlice != nil,
            normalizedSlice == normalizedJoined,
            trimmedCustom.isEmpty
                || SmsExtractorNormalizer.normalizeCounterparty(trimmedCustom) == normalizedSlice
        else { return nil }
        return try? UnicodeScalarSpan(
            source: sourceText,
            startScalar: startScalar,
            endScalar: endScalar,
            text: sliceText
        )
    }

    func owner(forTokenAt index: Int) -> GroundedEditorField? {
        if merchantTokenIndices.contains(index) { return .merchant }
        if amountTokenIndex == index { return .amount }
        if directionTokenIndex == index { return .direction }
        if accountTokenIndex == index { return .account }
        return nil
    }

    func fieldDisplayValue(for field: GroundedEditorField) -> String {
        switch field {
        case .merchant:
            let value = resolvedMerchant
            return value.isEmpty ? field.emptyPlaceholder : value
        case .amount:
            if let minor = resolvedAmountMinorUnits {
                return CurrencyFormatter.string(minorUnits: minor, currencyCode: currencyCode)
            }
            return field.emptyPlaceholder
        case .direction:
            let dirLabel: String
            switch direction {
            case .debit:
                dirLabel = "Debit (Out)"
            case .credit:
                dirLabel = "Credit (In)"
            case nil:
                return field.emptyPlaceholder
            }
            if let directionTokenIndex {
                return "\(dirLabel) · “\(tokens[directionTokenIndex].text)”"
            }
            return dirLabel
        case .account:
            if let accountReference {
                return accountReference.contains("@")
                    ? accountReference
                    : "··\(accountReference.suffix(4))"
            }
            return createNewAccount && !newAccountName.isEmpty ? newAccountName : field.emptyPlaceholder
        }
    }

    mutating func tapToken(
        at index: Int,
        accounts: [Account] = [],
        defaultSender: String = ""
    ) {
        guard tokens.indices.contains(index) else { return }
        lastAssignmentError = nil
        let token = tokens[index]

        switch activeField {
        case .merchant:
            clearOtherOwners(for: index, keeping: .merchant)
            if let existingPos = merchantTokenIndices.firstIndex(of: index) {
                merchantTokenIndices.remove(at: existingPos)
            } else {
                merchantTokenIndices.append(index)
                merchantTokenIndices.sort()
            }
            customMerchant = merchantTokenIndices.map { tokens[$0].text }.joined(separator: " ")

        case .amount:
            if amountTokenIndex == index {
                amountTokenIndex = nil
                return
            }
            guard
                let minorUnits = try? SmsExtractorNormalizer.minorUnits(
                    evidenceText: token.text,
                    currency: currencyCode
                ),
                minorUnits > 0
            else {
                lastAssignmentError = "“\(token.text)” is not a valid \(currencyCode) amount."
                return
            }
            clearOtherOwners(for: index, keeping: .amount)
            amountTokenIndex = index
            customAmountText = CurrencyFormatter.editableMajorUnits(minorUnits: minorUnits, currencyCode: currencyCode)

        case .direction:
            if directionTokenIndex == index {
                directionTokenIndex = nil
                return
            }
            clearOtherOwners(for: index, keeping: .direction)
            directionTokenIndex = index
            if let inferred = GroundedWordTokenizer.inferDirection(from: token.text) {
                direction = inferred
            }

        case .account:
            if accountTokenIndex == index {
                accountTokenIndex = nil
                return
            }
            guard let normalizedRef = SmsExtractorNormalizer.normalizeAccount(token.text) else {
                lastAssignmentError = "“\(token.text)” is not a valid account suffix or UPI ID."
                return
            }
            clearOtherOwners(for: index, keeping: .account)
            accountTokenIndex = index
            applyMatchedOrDefaultAccount(
                reference: normalizedRef,
                accounts: accounts,
                defaultSender: defaultSender
            )
        }
    }

    mutating func setDirection(_ newDirection: TransactionDirection) {
        direction = newDirection
        lastAssignmentError = nil
    }

    private mutating func clearOtherOwners(for index: Int, keeping field: GroundedEditorField) {
        if field != .merchant {
            merchantTokenIndices.removeAll { $0 == index }
        }
        if field != .amount, amountTokenIndex == index {
            amountTokenIndex = nil
        }
        if field != .direction, directionTokenIndex == index {
            directionTokenIndex = nil
        }
        if field != .account, accountTokenIndex == index {
            accountTokenIndex = nil
        }
    }

    private mutating func applyMatchedOrDefaultAccount(
        reference: String,
        accounts: [Account],
        defaultSender: String
    ) {
        if let matched = Self.uniqueSuffixMatch(normalizedReference: reference, in: accounts) {
            createNewAccount = false
            selectedAccountID = matched.id
            return
        }
        if let selectedAccountID, accounts.contains(where: { $0.id == selectedAccountID }) {
            return
        }
        createNewAccount = true
        selectedAccountID = nil
        let isVPA = reference.contains("@")
        newAccountName = isVPA ? "UPI account \(reference)" : "Account ••\(reference.suffix(4))"
        newAccountBank = defaultSender.trimmingCharacters(in: .whitespacesAndNewlines)
        newAccountKind = isVPA ? .account : .card
        newAccountSuffix = isVPA ? "" : reference
    }

    static func uniqueSuffixMatch(normalizedReference: String, in accounts: [Account]) -> Account? {
        guard !normalizedReference.contains("@") else { return nil }
        let matches = accounts.filter { account in
            guard let suffix = account.suffix?.filter({ $0.isASCII && $0.isNumber }), !suffix.isEmpty else {
                return false
            }
            if suffix == normalizedReference {
                return true
            }
            return suffix.count >= 4
                && normalizedReference.count >= 4
                && suffix.suffix(4) == normalizedReference.suffix(4)
        }
        return matches.count == 1 ? matches.first : nil
    }

    static func forReview(details: SmsReviewDetails, accounts: [Account]) -> GroundedEditorDraft {
        let tokens = GroundedWordTokenizer.tokenize(details.rawBody)
        let proposal = details.proposal
        let retained = details.retainedEvidence
        let currency = proposal?.currency ?? retained.slmFields[.amount]?.normalizedAmount?.currency
            ?? details.primaryCurrency

        var draft = GroundedEditorDraft(
            mode: .review,
            sourceText: details.rawBody,
            tokens: tokens,
            currencyCode: currency,
            isManualFallbackExpanded: tokens.isEmpty
        )

        if let amountSpan = proposal?.amountSpan ?? retained.slmFields[.amount]?.sourceSpan {
            draft.amountTokenIndex = matchingTokenIndex(for: amountSpan, in: tokens)
        }
        if let amountMinor = proposal?.amountMinorUnits ?? retained.slmFields[.amount]?.normalizedAmount?.minorUnits {
            draft.customAmountText = CurrencyFormatter.editableMajorUnits(
                minorUnits: amountMinor,
                currencyCode: currency
            )
        }

        if let dirRaw = proposal?.direction ?? retained.slmFields[.direction]?.normalizedDirection?.rawValue {
            draft.direction = TransactionDirection(rawValue: dirRaw)
        }
        if let dirSpan = proposal?.directionSpan ?? retained.slmFields[.direction]?.sourceSpan {
            draft.directionTokenIndex = matchingTokenIndex(for: dirSpan, in: tokens)
        }

        if let accSpan = proposal?.accountSpan ?? retained.slmFields[.account]?.sourceSpan {
            draft.accountTokenIndex = matchingTokenIndex(for: accSpan, in: tokens)
        }

        if let merchSpan = proposal?.counterpartySpan ?? retained.slmFields[.counterparty]?.sourceSpan {
            draft.merchantTokenIndices = matchingTokenIndices(for: merchSpan, in: tokens)
        }
        if let merchantText = proposal?.counterparty ?? retained.slmFields[.counterparty]?.normalizedCounterparty {
            draft.customMerchant = merchantText
        }

        let suggestedID = details.suggestedAccountID ?? proposal?.resolvedAccountID
        if let suggestedID, accounts.contains(where: { $0.id == suggestedID }) {
            draft.createNewAccount = false
            draft.selectedAccountID = suggestedID
        } else if let ref = proposal?.accountReference ?? retained.slmFields[.account]?.normalizedAccount {
            draft.applyMatchedOrDefaultAccount(
                reference: ref,
                accounts: accounts,
                defaultSender: details.sender
            )
        } else if accounts.isEmpty {
            draft.createNewAccount = true
            draft.newAccountBank = details.sender.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            draft.createNewAccount = false
            draft.selectedAccountID = accounts.first?.id
        }

        return draft
    }

    static func forEdit(
        transaction: Transaction,
        sourceBody: String,
        accounts: [Account]
    ) -> GroundedEditorDraft {
        let tokens = GroundedWordTokenizer.tokenize(sourceBody)
        var draft = GroundedEditorDraft(
            mode: .edit,
            sourceText: sourceBody,
            tokens: tokens,
            direction: transaction.direction,
            currencyCode: transaction.currencyCode,
            customMerchant: transaction.merchant,
            customAmountText: CurrencyFormatter.editableMajorUnits(
                minorUnits: transaction.amountMinorUnits,
                currencyCode: transaction.currencyCode
            ),
            selectedAccountID: transaction.accountID,
            createNewAccount: accounts.isEmpty,
            isManualFallbackExpanded: tokens.isEmpty
        )

        var usedIndices: Set<Int> = []
        let targetMajor = CurrencyFormatter.editableMajorUnits(
            minorUnits: transaction.amountMinorUnits,
            currencyCode: transaction.currencyCode
        )

        for token in tokens {
            if let minor = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: token.text,
                currency: transaction.currencyCode
            ),
                minor == transaction.amountMinorUnits
                    || CurrencyFormatter.editableMajorUnits(minorUnits: minor, currencyCode: transaction.currencyCode)
                        == targetMajor
            {
                draft.amountTokenIndex = token.index
                usedIndices.insert(token.index)
                break
            }
        }

        for token in tokens where !usedIndices.contains(token.index) {
            if GroundedWordTokenizer.inferDirection(from: token.text) == transaction.direction {
                draft.directionTokenIndex = token.index
                usedIndices.insert(token.index)
                break
            }
        }

        let accountDigits: String? =
            accounts.first(where: { $0.id == transaction.accountID })?.suffix
            ?? transaction.accountLabel?.filter { $0.isASCII && $0.isNumber }
        if let accountDigits, !accountDigits.isEmpty {
            let suffix4 = String(accountDigits.suffix(4))
            for token in tokens where !usedIndices.contains(token.index) {
                if let ref = SmsExtractorNormalizer.normalizeAccount(token.text),
                    ref.hasSuffix(suffix4) || suffix4.hasSuffix(ref)
                {
                    draft.accountTokenIndex = token.index
                    usedIndices.insert(token.index)
                    break
                }
            }
        }

        let merchantWords = transaction.merchant
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map { $0.filter { $0.isLetter || $0.isNumber } }
            .filter { $0.count >= 2 }
        if !merchantWords.isEmpty {
            for token in tokens where !usedIndices.contains(token.index) {
                let cleanToken = token.text.lowercased().filter { $0.isLetter || $0.isNumber }
                if merchantWords.contains(where: { !cleanToken.isEmpty && cleanToken.contains($0) }) {
                    draft.merchantTokenIndices.append(token.index)
                }
            }
        }

        return draft
    }

    private static func matchingTokenIndex(
        for span: UnicodeScalarSpan,
        in tokens: [GroundedWordToken]
    ) -> Int? {
        if let exact = tokens.first(where: {
            $0.span.startScalar <= span.startScalar && $0.span.endScalar >= span.endScalar
        }) {
            return exact.index
        }
        return tokens.first(where: {
            $0.span.endScalar > span.startScalar && $0.span.startScalar < span.endScalar
        })?.index
    }

    private static func matchingTokenIndices(
        for span: UnicodeScalarSpan,
        in tokens: [GroundedWordToken]
    ) -> [Int] {
        tokens
            .filter { $0.span.endScalar > span.startScalar && $0.span.startScalar < span.endScalar }
            .map(\.index)
    }
}

nonisolated enum GroundedEditorSubmissionError: Error, Equatable, Sendable {
    case missingAmount
    case missingGroundedAmountSpan
    case missingDirection
    case missingMerchant
    case missingAccount
    case invalidNewAccountSuffix
}

nonisolated struct GroundedManualFollowUp: Equatable, Sendable {
    let merchant: String
    let amountMinorUnits: Int64
    let direction: TransactionDirection
    let currencyCode: String
}

nonisolated struct GroundedReviewSubmission: Equatable, Sendable {
    let kind: ReviewCommandKind
    let corrections: [SmsFieldCorrection]
    let manualFollowUp: GroundedManualFollowUp?
}

nonisolated enum GroundedEditorCommandBuilder {
    static func buildReviewSubmission(
        draft: GroundedEditorDraft,
        details: SmsReviewDetails
    ) throws -> GroundedReviewSubmission {
        guard let targetAmount = draft.resolvedAmountMinorUnits, targetAmount > 0 else {
            throw GroundedEditorSubmissionError.missingAmount
        }
        guard
            let groundedAmountSpan = draft.amountSpan
                ?? details.proposal?.amountSpan
                ?? details.retainedEvidence.slmFields[.amount]?.sourceSpan,
            let groundedAmountMinor = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: groundedAmountSpan.text,
                currency: draft.currencyCode
            ),
            groundedAmountMinor > 0
        else {
            throw GroundedEditorSubmissionError.missingGroundedAmountSpan
        }
        guard let direction = draft.direction else {
            throw GroundedEditorSubmissionError.missingDirection
        }

        if draft.createNewAccount {
            let trimmedName = draft.newAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else {
                throw GroundedEditorSubmissionError.missingAccount
            }
            let trimmedSuffix = draft.newAccountSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSuffix.isEmpty {
                let isValid =
                    (3...8).contains(trimmedSuffix.count)
                    && trimmedSuffix.allSatisfy { $0.isASCII && $0.isNumber }
                guard isValid else {
                    throw GroundedEditorSubmissionError.invalidNewAccountSuffix
                }
            }
        } else if draft.selectedAccountID == nil {
            throw GroundedEditorSubmissionError.missingAccount
        }

        var corrections: [SmsFieldCorrection] = []
        func append(
            _ field: String,
            classification: SmsFieldGroundingClassification,
            span: UnicodeScalarSpan?,
            value: String
        ) {
            corrections.append(
                SmsFieldCorrection(
                    field: field,
                    classification: classification,
                    previousRevisionID: nil,
                    candidateID: nil,
                    evidence: nil,
                    scalarEvidence: span,
                    newValue: value
                )
            )
        }

        append(
            "currency",
            classification: .suppliedManualUngroundedValue,
            span: nil,
            value: draft.currencyCode
        )
        append(
            "amount",
            classification: .suppliedSourceSupportedCandidateMiss,
            span: groundedAmountSpan,
            value: String(groundedAmountMinor)
        )
        append(
            "direction",
            classification: draft.directionSpan == nil
                ? .suppliedManualUngroundedValue
                : .suppliedSourceSupportedCandidateMiss,
            span: draft.directionSpan,
            value: direction.rawValue
        )

        if let accountRef = draft.accountReference, let accountSpan = draft.accountSpan {
            append(
                "account",
                classification: .suppliedSourceSupportedCandidateMiss,
                span: accountSpan,
                value: accountRef
            )
        } else if details.proposal != nil {
            append(
                "account",
                classification: .suppliedManualUngroundedValue,
                span: nil,
                value: ""
            )
        }

        var groundedMerchantValue: String?
        if let merchantSpan = draft.merchantSpan,
            let normalized = SmsExtractorNormalizer.normalizeCounterparty(merchantSpan.text)
        {
            append(
                "counterparty",
                classification: .suppliedSourceSupportedCandidateMiss,
                span: merchantSpan,
                value: normalized
            )
            groundedMerchantValue = normalized
        } else {
            append(
                "counterparty",
                classification: .suppliedManualUngroundedValue,
                span: nil,
                value: ""
            )
        }

        if !draft.createNewAccount, let accountID = draft.selectedAccountID {
            append(
                "account_id",
                classification: .suppliedManualUngroundedValue,
                span: nil,
                value: accountID.uuidString.lowercased()
            )
        } else {
            append(
                "new_account_name",
                classification: .suppliedManualUngroundedValue,
                span: nil,
                value: draft.newAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            let trimmedBank = draft.newAccountBank.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedBank.isEmpty {
                append(
                    "new_account_bank",
                    classification: .suppliedManualUngroundedValue,
                    span: nil,
                    value: trimmedBank
                )
            }
            append(
                "new_account_kind",
                classification: .suppliedManualUngroundedValue,
                span: nil,
                value: draft.newAccountKind.rawValue
            )
            let trimmedSuffix = draft.newAccountSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSuffix.isEmpty {
                append(
                    "new_account_suffix",
                    classification: .suppliedManualUngroundedValue,
                    span: nil,
                    value: trimmedSuffix
                )
            }
        }

        let desiredMerchant = draft.resolvedMerchant
        let needsMerchantFollowUp =
            !desiredMerchant.isEmpty
            && desiredMerchant != (groundedMerchantValue ?? "Unspecified counterparty")
        let needsAmountFollowUp = targetAmount != groundedAmountMinor
        let manualFollowUp: GroundedManualFollowUp? =
            (needsMerchantFollowUp || needsAmountFollowUp)
            ? GroundedManualFollowUp(
                merchant: desiredMerchant.isEmpty
                    ? (groundedMerchantValue ?? "Unspecified counterparty")
                    : desiredMerchant,
                amountMinorUnits: targetAmount,
                direction: direction,
                currencyCode: draft.currencyCode
            )
            : nil

        return GroundedReviewSubmission(
            kind: .correct,
            corrections: corrections,
            manualFollowUp: manualFollowUp
        )
    }

    static func buildEditCommand(
        draft: GroundedEditorDraft,
        transaction: Transaction,
        resolvedAccountID: UUID,
        previousRevision: SmsTransactionRevision?,
        actionID: UUID = UUID()
    ) throws -> TransactionProjectionEditCommand {
        guard let minorUnits = draft.resolvedAmountMinorUnits, minorUnits > 0 else {
            throw GroundedEditorSubmissionError.missingAmount
        }
        guard let direction = draft.direction else {
            throw GroundedEditorSubmissionError.missingDirection
        }
        let trimmedMerchant = draft.resolvedMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMerchant.isEmpty else {
            throw GroundedEditorSubmissionError.missingMerchant
        }

        var corrections: [SmsFieldCorrection] = []
        let previousRevisionID = previousRevision?.id

        func makeEvidence(_ span: UnicodeScalarSpan?) -> SmsEvidenceSpan? {
            guard let span else { return nil }
            let source = draft.sourceText
            guard let range = try? span.stringRange(in: source) else { return nil }
            let startChar = source.distance(from: source.startIndex, to: range.lowerBound)
            let endChar = source.distance(from: source.startIndex, to: range.upperBound)
            let startUTF8 = source[..<range.lowerBound].utf8.count
            let endUTF8 = startUTF8 + source[range].utf8.count
            return SmsEvidenceSpan(
                startCharacter: startChar,
                endCharacter: endChar,
                startUTF8: startUTF8,
                endUTF8: endUTF8,
                text: span.text
            )
        }

        if transaction.amountMinorUnits != minorUnits {
            let span = draft.amountSpan
            corrections.append(
                SmsFieldCorrection(
                    field: "amount_minor_units",
                    classification: span != nil
                        ? .suppliedSourceSupportedCandidateMiss
                        : .suppliedManualUngroundedValue,
                    previousRevisionID: previousRevisionID,
                    candidateID: nil,
                    evidence: makeEvidence(span),
                    scalarEvidence: span,
                    newValue: String(minorUnits)
                )
            )
        }
        if transaction.merchant != trimmedMerchant {
            let span = draft.merchantSpan
            corrections.append(
                SmsFieldCorrection(
                    field: "counterparty",
                    classification: span != nil
                        ? .suppliedSourceSupportedCandidateMiss
                        : .suppliedManualUngroundedValue,
                    previousRevisionID: previousRevisionID,
                    candidateID: nil,
                    evidence: makeEvidence(span),
                    scalarEvidence: span,
                    newValue: trimmedMerchant
                )
            )
        }
        if transaction.direction != direction {
            let span = draft.directionSpan
            corrections.append(
                SmsFieldCorrection(
                    field: "direction",
                    classification: span != nil
                        ? .suppliedSourceSupportedCandidateMiss
                        : .suppliedManualUngroundedValue,
                    previousRevisionID: previousRevisionID,
                    candidateID: nil,
                    evidence: makeEvidence(span),
                    scalarEvidence: span,
                    newValue: direction.rawValue
                )
            )
        }
        if transaction.accountID != resolvedAccountID {
            let span = draft.accountSpan
            corrections.append(
                SmsFieldCorrection(
                    field: "account_id",
                    classification: span != nil
                        ? .suppliedSourceSupportedCandidateMiss
                        : .suppliedManualUngroundedValue,
                    previousRevisionID: previousRevisionID,
                    candidateID: nil,
                    evidence: makeEvidence(span),
                    scalarEvidence: span,
                    newValue: resolvedAccountID.uuidString.lowercased()
                )
            )
        }

        return TransactionProjectionEditCommand(
            actionID: actionID,
            transactionID: transaction.id,
            expectedRevision: previousRevision?.revision ?? -1,
            amountMinorUnits: minorUnits,
            currencyCode: draft.currencyCode,
            direction: direction,
            merchant: trimmedMerchant,
            accountID: resolvedAccountID,
            occurredAt: transaction.occurredAt,
            corrections: corrections
        )
    }
}
