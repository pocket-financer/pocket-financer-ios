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
            "Tap words"
        case .direction:
            "Tap or set"
        case .account:
            "Tap words"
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

struct GroundedEditorDraft: Equatable, Sendable {
    let mode: GroundedEditorMode
    let sourceText: String
    let tokens: [GroundedWordToken]

    var activeField: GroundedEditorField = .merchant
    var merchantTokenIndices: [Int] = []
    var amountTokenIndices: [Int] = []
    var directionTokenIndex: Int?
    var accountTokenIndices: [Int] = []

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
        return joinedTokens(merchantTokenIndices)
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
        return parseSelectedAmountMinorUnits()
    }

    var amountSpan: UnicodeScalarSpan? {
        guard !amountTokenIndices.isEmpty, let targetMinor = parseSelectedAmountMinorUnits() else {
            return nil
        }
        if let resolved = resolvedAmountMinorUnits, resolved != targetMinor {
            return nil
        }
        if let contiguous = contiguousSpan(for: amountTokenIndices),
            let contiguousMinor = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: contiguous.text,
                currency: currencyCode
            ),
            contiguousMinor == targetMinor
        {
            return contiguous
        }
        for index in amountTokenIndices.sorted() where tokens.indices.contains(index) {
            let span = tokens[index].span
            if let tokenMinor = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: span.text,
                currency: currencyCode
            ),
                tokenMinor == targetMinor
            {
                return span
            }
        }
        return nil
    }

    var directionSpan: UnicodeScalarSpan? {
        guard let directionTokenIndex, tokens.indices.contains(directionTokenIndex), let direction else { return nil }
        let tokenSpan = tokens[directionTokenIndex].span
        guard SmsExtractorNormalizer.isDirectionGrounded(direction.rawValue, in: tokenSpan.text) else {
            return nil
        }
        return tokenSpan
    }

    var accountSpan: UnicodeScalarSpan? {
        guard !accountTokenIndices.isEmpty else { return nil }
        if let contiguous = contiguousSpan(for: accountTokenIndices),
            SmsExtractorNormalizer.normalizeAccount(contiguous.text) != nil
        {
            return contiguous
        }
        for index in accountTokenIndices.sorted() where tokens.indices.contains(index) {
            let span = tokens[index].span
            if SmsExtractorNormalizer.normalizeAccount(span.text) != nil {
                return span
            }
        }
        return nil
    }

    var accountReference: String? {
        let joined = joinedTokens(accountTokenIndices)
        if !joined.isEmpty, let normalized = SmsExtractorNormalizer.normalizeAccount(joined) {
            return normalized
        }
        guard let accountSpan else { return nil }
        return SmsExtractorNormalizer.normalizeAccount(accountSpan.text)
    }

    var merchantSpan: UnicodeScalarSpan? {
        guard let slice = contiguousSpan(for: merchantTokenIndices) else { return nil }
        let trimmedCustom = customMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let normalizedSlice = SmsExtractorNormalizer.normalizeCounterparty(slice.text),
            trimmedCustom.isEmpty
                || SmsExtractorNormalizer.normalizeCounterparty(trimmedCustom) == normalizedSlice
        else { return nil }
        return slice
    }

    func owner(forTokenAt index: Int) -> GroundedEditorField? {
        if merchantTokenIndices.contains(index) { return .merchant }
        if amountTokenIndices.contains(index) { return .amount }
        if directionTokenIndex == index { return .direction }
        if accountTokenIndices.contains(index) { return .account }
        return nil
    }

    func fieldDisplayValue(for field: GroundedEditorField, accounts: [Account] = []) -> String {
        switch field {
        case .merchant:
            let value = resolvedMerchant
            return value.isEmpty ? field.emptyPlaceholder : value
        case .amount:
            if let minor = resolvedAmountMinorUnits {
                return CurrencyFormatter.string(minorUnits: minor, currencyCode: currencyCode)
            }
            let rawAmountSelection = joinedTokens(amountTokenIndices)
            return rawAmountSelection.isEmpty ? field.emptyPlaceholder : rawAmountSelection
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
            if let directionTokenIndex, tokens.indices.contains(directionTokenIndex) {
                return "\(dirLabel) · “\(tokens[directionTokenIndex].text)”"
            }
            return dirLabel
        case .account:
            if !createNewAccount,
                let selectedAccountID,
                let matched = accounts.first(where: { $0.id == selectedAccountID })
            {
                return TransactionAccountFilter.displayLabel(for: matched)
            }
            let trimmedNewAccountName = newAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
            if createNewAccount && !trimmedNewAccountName.isEmpty {
                return trimmedNewAccountName
            }
            let joined = joinedTokens(accountTokenIndices)
            if let accountReference {
                let isVPA = accountReference.contains("@")
                let suffixLabel = isVPA ? accountReference : "··\(accountReference.suffix(4))"
                let institution = Self.extractAccountInstitutionWords(from: joined, reference: accountReference)
                return institution.isEmpty ? suffixLabel : "\(institution) \(suffixLabel)"
            }
            if !joined.isEmpty {
                return joined
            }
            return field.emptyPlaceholder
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
            Self.toggleIndex(index, in: &merchantTokenIndices)
            customMerchant = joinedTokens(merchantTokenIndices)

        case .amount:
            if amountTokenIndices.contains(index) {
                Self.toggleIndex(index, in: &amountTokenIndices)
            } else {
                let hasDigits = token.text.contains(where: \.isNumber)
                let isCurrencyToken = Self.detectCurrencyCode(in: [token.text]) != nil
                guard hasDigits || isCurrencyToken else {
                    lastAssignmentError = "Select words containing digits or currency codes for amount."
                    return
                }
                clearOtherOwners(for: index, keeping: .amount)
                Self.toggleIndex(index, in: &amountTokenIndices)
            }
            let amountTexts = amountTokenIndices.compactMap { tokens.indices.contains($0) ? tokens[$0].text : nil }
            if let detectedCurrency = Self.detectCurrencyCode(in: amountTexts) {
                currencyCode = detectedCurrency
            }
            if let minorUnits = parseSelectedAmountMinorUnits() {
                customAmountText = CurrencyFormatter.editableMajorUnits(
                    minorUnits: minorUnits,
                    currencyCode: currencyCode
                )
            } else {
                customAmountText = ""
            }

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
            clearOtherOwners(for: index, keeping: .account)
            Self.toggleIndex(index, in: &accountTokenIndices)
            applyMultiWordAccountSelection(accounts: accounts, defaultSender: defaultSender)
        }
    }

    mutating func setDirection(_ newDirection: TransactionDirection) {
        direction = newDirection
        lastAssignmentError = nil
    }

    func canSubmitForReview(details: SmsReviewDetails?) -> Bool {
        guard let details else { return false }
        return (try? GroundedEditorCommandBuilder.buildReviewSubmission(draft: self, details: details)) != nil
    }

    func canSubmitForEdit(accounts: [Account]) -> Bool {
        (try? GroundedEditorCommandBuilder.validateEditDraft(self, accounts: accounts)) != nil
    }

    private static func toggleIndex(_ index: Int, in list: inout [Int]) {
        if let existingPos = list.firstIndex(of: index) {
            list.remove(at: existingPos)
        } else {
            list.append(index)
            list.sort()
        }
    }

    private mutating func clearOtherOwners(for index: Int, keeping field: GroundedEditorField) {
        if field != .merchant {
            merchantTokenIndices.removeAll { $0 == index }
        }
        if field != .amount {
            amountTokenIndices.removeAll { $0 == index }
        }
        if field != .direction, directionTokenIndex == index {
            directionTokenIndex = nil
        }
        if field != .account {
            accountTokenIndices.removeAll { $0 == index }
        }
    }

    private func joinedTokens(_ indices: [Int]) -> String {
        indices
            .sorted()
            .compactMap { tokens.indices.contains($0) ? tokens[$0].text : nil }
            .joined(separator: " ")
    }

    private func contiguousSpan(for indices: [Int]) -> UnicodeScalarSpan? {
        guard !indices.isEmpty else { return nil }
        let sorted = indices.sorted()
        guard
            let first = sorted.first,
            let last = sorted.last,
            tokens.indices.contains(first),
            tokens.indices.contains(last)
        else { return nil }
        let startScalar = tokens[first].span.startScalar
        let endScalar = tokens[last].span.endScalar
        let scalars = sourceText.unicodeScalars
        guard
            let lower = scalars.index(scalars.startIndex, offsetBy: startScalar, limitedBy: scalars.endIndex),
            let upper = scalars.index(scalars.startIndex, offsetBy: endScalar, limitedBy: scalars.endIndex),
            lower < upper
        else { return nil }
        let sliceText = String(scalars[lower..<upper])
        let joined = joinedTokens(sorted)
        guard
            let normalizedSlice = SmsExtractorNormalizer.normalizeCounterparty(sliceText),
            let normalizedJoined = SmsExtractorNormalizer.normalizeCounterparty(joined),
            normalizedSlice == normalizedJoined
        else { return nil }
        return try? UnicodeScalarSpan(
            source: sourceText,
            startScalar: startScalar,
            endScalar: endScalar,
            text: sliceText
        )
    }

    private func parseSelectedAmountMinorUnits() -> Int64? {
        guard !amountTokenIndices.isEmpty else { return nil }
        let joined = joinedTokens(amountTokenIndices)
        if let minor = try? SmsExtractorNormalizer.minorUnits(evidenceText: joined, currency: currencyCode),
            minor > 0
        {
            return minor
        }
        for index in amountTokenIndices.sorted().reversed() where tokens.indices.contains(index) {
            if let minor = try? SmsExtractorNormalizer.minorUnits(
                evidenceText: tokens[index].text,
                currency: currencyCode
            ),
                minor > 0
            {
                return minor
            }
        }
        return nil
    }

    private mutating func applyMultiWordAccountSelection(
        accounts: [Account],
        defaultSender: String
    ) {
        let joined = joinedTokens(accountTokenIndices)
        guard !joined.isEmpty else {
            createNewAccount = false
            selectedAccountID = nil
            newAccountName = ""
            newAccountBank = ""
            newAccountSuffix = ""
            return
        }

        if let normalizedRef = accountReference {
            applyMatchedOrDefaultAccount(
                reference: normalizedRef,
                joinedSelection: joined,
                accounts: accounts,
                defaultSender: defaultSender
            )
            return
        }

        let institution = Self.extractAccountInstitutionWords(from: joined, reference: nil)
        guard !institution.isEmpty else { return }
        let institutionMatches = accounts.filter { account in
            let label = TransactionAccountFilter.displayLabel(for: account)
            return label.localizedCaseInsensitiveContains(institution)
                || account.bank.localizedCaseInsensitiveContains(institution)
                || account.name.localizedCaseInsensitiveContains(institution)
        }
        if institutionMatches.count == 1 {
            createNewAccount = false
            selectedAccountID = institutionMatches[0].id
        } else {
            createNewAccount = true
            selectedAccountID = nil
            newAccountName = institution
            newAccountBank = institution
            newAccountKind = joined.lowercased().contains("card") ? .card : .account
            newAccountSuffix = ""
        }
    }

    private mutating func applyMatchedOrDefaultAccount(
        reference: String,
        joinedSelection: String = "",
        accounts: [Account],
        defaultSender: String
    ) {
        if let matched = Self.uniqueSuffixMatch(normalizedReference: reference, in: accounts) {
            createNewAccount = false
            selectedAccountID = matched.id
            return
        }
        createNewAccount = true
        selectedAccountID = nil
        let isVPA = reference.contains("@")
        let institution = Self.extractAccountInstitutionWords(from: joinedSelection, reference: reference)
        let senderBank = defaultSender.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBank = institution.isEmpty ? senderBank : institution
        if isVPA {
            newAccountName = institution.isEmpty ? "UPI account \(reference)" : "\(institution) \(reference)"
            newAccountKind = .account
            newAccountSuffix = ""
        } else {
            let prefix = institution.isEmpty ? "Account" : institution
            newAccountName = "\(prefix) ••\(reference.suffix(4))"
            newAccountKind = joinedSelection.lowercased().contains("card") ? .card : .account
            newAccountSuffix = reference
        }
        newAccountBank = resolvedBank
    }

    private static func detectCurrencyCode(in rawTokens: [String]) -> String? {
        for raw in rawTokens {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let upper = trimmed.uppercased().filter(\.isLetter)
            if PrimaryCurrencySettings.supportedCodes.contains(upper) {
                return upper
            }
            if trimmed.contains("₹") || upper == "RS" || upper == "INR" {
                return "INR"
            }
            if trimmed.contains("€") {
                return "EUR"
            }
            if trimmed.contains("£") {
                return "GBP"
            }
            if trimmed.contains("¥") {
                return "JPY"
            }
            if trimmed.contains("$") {
                return "USD"
            }
        }
        return nil
    }

    private static func extractAccountInstitutionWords(from text: String, reference: String?) -> String {
        let fillerWords: Set<String> = [
            "a/c", "ac", "acct", "account", "card", "from", "to", "on", "via", "at", "no", "number", "the",
        ]
        let refDigits = reference?.filter { $0.isASCII && $0.isNumber } ?? ""
        let kept = text.split(whereSeparator: \.isWhitespace).compactMap { substring -> String? in
            let word = String(substring)
            let lowered = word.lowercased()
            if fillerWords.contains(lowered) {
                return nil
            }
            if lowered.contains("@") {
                return nil
            }
            let wordDigits = word.filter { $0.isASCII && $0.isNumber }
            if !wordDigits.isEmpty && (wordDigits == refDigits || wordDigits.count >= 3) {
                return nil
            }
            return word
        }
        return kept.joined(separator: " ")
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
        let fallbackCurrency = retained.slmFields[.amount]?.normalizedAmount?.currency ?? details.primaryCurrency
        let currency = proposal?.currency ?? fallbackCurrency

        var draft = GroundedEditorDraft(
            mode: .review,
            sourceText: details.rawBody,
            tokens: tokens,
            currencyCode: currency,
            isManualFallbackExpanded: tokens.isEmpty
        )

        if let amountSpan = proposal?.amountSpan ?? retained.slmFields[.amount]?.sourceSpan {
            draft.amountTokenIndices = matchingTokenIndices(for: amountSpan, in: tokens)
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
            draft.accountTokenIndices = matchingTokenIndices(for: accSpan, in: tokens)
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
                joinedSelection: draft.joinedTokens(draft.accountTokenIndices),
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
                draft.amountTokenIndices = [token.index]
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
                    draft.accountTokenIndices = [token.index]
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
    let changedMerchant: Bool
    let changedAmount: Bool

    init(
        merchant: String,
        amountMinorUnits: Int64,
        direction: TransactionDirection,
        currencyCode: String,
        changedMerchant: Bool = true,
        changedAmount: Bool = false
    ) {
        self.merchant = merchant
        self.amountMinorUnits = amountMinorUnits
        self.direction = direction
        self.currencyCode = currencyCode
        self.changedMerchant = changedMerchant
        self.changedAmount = changedAmount
    }
}

nonisolated struct GroundedReviewSubmission: Equatable, Sendable {
    let kind: ReviewCommandKind
    let corrections: [SmsFieldCorrection]
    let manualFollowUp: GroundedManualFollowUp?
}

enum GroundedEditorCommandBuilder {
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

        let desiredMerchant = draft.resolvedMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let baselineMerchant = groundedMerchantValue ?? "Unspecified counterparty"
        let needsMerchantFollowUp =
            !desiredMerchant.isEmpty
            && desiredMerchant != baselineMerchant
        let needsAmountFollowUp = targetAmount != groundedAmountMinor
        let manualFollowUp: GroundedManualFollowUp? =
            (needsMerchantFollowUp || needsAmountFollowUp)
            ? GroundedManualFollowUp(
                merchant: desiredMerchant.isEmpty ? baselineMerchant : desiredMerchant,
                amountMinorUnits: targetAmount,
                direction: direction,
                currencyCode: draft.currencyCode,
                changedMerchant: needsMerchantFollowUp,
                changedAmount: needsAmountFollowUp
            )
            : nil

        return GroundedReviewSubmission(
            kind: .correct,
            corrections: corrections,
            manualFollowUp: manualFollowUp
        )
    }

    static func validateEditDraft(_ draft: GroundedEditorDraft, accounts: [Account]) throws {
        guard let minorUnits = draft.resolvedAmountMinorUnits, minorUnits > 0 else {
            throw GroundedEditorSubmissionError.missingAmount
        }
        guard draft.direction != nil else {
            throw GroundedEditorSubmissionError.missingDirection
        }
        let trimmedMerchant = draft.resolvedMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedMerchant.isEmpty else {
            throw GroundedEditorSubmissionError.missingMerchant
        }
        if !draft.createNewAccount,
            let selectedID = draft.selectedAccountID,
            accounts.contains(where: { $0.id == selectedID })
        {
            return
        }
        let trimmedName = draft.newAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw GroundedEditorSubmissionError.missingAccount
        }
        let trimmedSuffix = draft.newAccountSuffix.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSuffix.isEmpty {
            let valid = (3...8).contains(trimmedSuffix.count) && trimmedSuffix.allSatisfy { $0.isASCII && $0.isNumber }
            guard valid else { throw GroundedEditorSubmissionError.invalidNewAccountSuffix }
        }
    }

    static func buildManualFollowUpEditCommand(
        followUp: GroundedManualFollowUp,
        transaction: Transaction,
        accountID: UUID,
        previousRevision: SmsTransactionRevision?,
        actionID: UUID = UUID()
    ) -> TransactionProjectionEditCommand {
        let previousRevisionID = previousRevision?.id
        var corrections: [SmsFieldCorrection] = []
        if followUp.changedMerchant {
            corrections.append(
                SmsFieldCorrection(
                    field: "counterparty",
                    classification: .suppliedManualUngroundedValue,
                    previousRevisionID: previousRevisionID,
                    candidateID: nil,
                    evidence: nil,
                    scalarEvidence: nil,
                    newValue: followUp.merchant
                )
            )
        }
        if followUp.changedAmount {
            corrections.append(
                SmsFieldCorrection(
                    field: "amount_minor_units",
                    classification: .suppliedManualUngroundedValue,
                    previousRevisionID: previousRevisionID,
                    candidateID: nil,
                    evidence: nil,
                    scalarEvidence: nil,
                    newValue: String(followUp.amountMinorUnits)
                )
            )
        }
        return TransactionProjectionEditCommand(
            actionID: actionID,
            transactionID: transaction.id,
            expectedRevision: previousRevision?.revision ?? -1,
            amountMinorUnits: followUp.amountMinorUnits,
            currencyCode: followUp.currencyCode,
            direction: followUp.direction,
            merchant: followUp.merchant,
            accountID: accountID,
            occurredAt: transaction.occurredAt,
            corrections: corrections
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

        if transaction.currencyCode.uppercased() != draft.currencyCode.uppercased() {
            corrections.append(
                SmsFieldCorrection(
                    field: "currency",
                    classification: .suppliedManualUngroundedValue,
                    previousRevisionID: previousRevisionID,
                    candidateID: nil,
                    evidence: nil,
                    scalarEvidence: nil,
                    newValue: draft.currencyCode.uppercased()
                )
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
