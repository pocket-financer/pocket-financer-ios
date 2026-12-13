import Foundation

/// Pure, deterministic, strictly fail-open alert prefilter (`pocketfinancer.alert-prefilter/2`).
///
/// Mirrors `pocketfinancer_sms.prefilter` identically: inspects only the immutable
/// SMS or canonical notification body and excludes unambiguously non-transactional
/// messages before inference.
nonisolated enum SmsPrefilter {
    static let policyID = "pocketfinancer.alert-prefilter/2"

    enum Decision: String, Equatable, Sendable {
        case pass
        case exclude
    }

    enum Reason: String, Equatable, Sendable {
        case empty
        case osSensitiveRedacted = "os_sensitive_redacted"
        case noDigits = "no_digits"
        case notificationGroupSummary = "notification_group_summary"
        case gamingPromo = "gaming_promo"
        case collectOrMandateRequest = "collect_or_mandate_request"
        case otpVerification = "otp_verification"
        case telecomNotice = "telecom_notice"
        case brokerageEodReport = "brokerage_eod_report"
        case noFinancialCue = "no_financial_cue"
        case eligible
    }

    struct Result: Equatable, Sendable {
        let decision: Decision
        let reason: Reason
    }

    private static let hasDigit = RegexPattern(#"\d"#, options: [])
    private static let leadingAppHeader = RegexPattern(
        #"^\[[^\]\r\n]{1,64}\][ \t]*\r?\n+"#,
        options: [.caseInsensitive]
    )
    private static let osSensitiveRedacted = RegexPattern(
        #"^(?:sensitive\s+(?:notification\s+)?content\s+hidden|"#
            + #"notification\s+content\s+hidden|"#
            + #"contents?\s+hidden)"#
            + #"(?:\s*\(\d+\s+(?:messages?|notifications?)\))?\.?$"#
    )
    private static let notificationGroupSummary = RegexPattern(
        #"^(?:you\s+have\s+)?\d{1,4}\s+(?:new\s+|unread\s+)?"#
            + #"(?:notifications?|messages?|alerts?|emails?|updates?)"#
            + #"(?:\s+from\s+\d+\s+(?:chats?|conversations?|senders?))?\.?$"#
    )
    // Future/conditional/negated clauses (for example, "Once approved, money will
    // be debited") must not count as completed movement inside the guard.
    private static let futureOrConditional = RegexPattern(
        #"(?:"#
            + #"\b(?:once\s+approved|on\s+approving\s+the\s+request)\b[^.!?\n]*|"#
            + #"\b(?:will|shall|may|might|would|should|scheduled\s+to|set\s+to|about\s+to|"#
            + #"going\s+to|yet\s+to|not(?:\s+been)?)\s+"#
            + #"(?:be\s+)?(?:debited|credited|spent|deducted|withdrawn|deposited|transferred|"#
            + #"refunded|reversed|charged|paid|purchased)\b"#
            + #")"#
    )
    private static let isoCodes =
        #"aed|aud|brl|cad|chf|cny|czk|dkk|eur|gbp|hkd|huf|idr|ils|inr|jpy|krw|"#
        + #"mxn|myr|nok|nzd|php|pln|ron|sar|sek|sgd|thb|try|twd|usd|vnd|zar"#
    private static let currencyMarkerPattern =
        #"(?:(?<![a-z])(?:rs\.?|"# + isoCodes + #")(?![a-z])|"#
        + #"(?<![a-z])(?:s|a|au|c|ca|hk|nz|r|nt)?\$|"#
        + #"(?<![a-z])(?:fr\.?|rm|kr)(?=\s*\d)|"#
        + #"₹|€|£|¥|₪|₩|₱|฿|₺|₫|zł)"#
    private static let currencyMarker = RegexPattern(currencyMarkerPattern)
    private static let completedGuard = RegexPattern(
        #"(?:"#
            + #"\b(?:debited|credited|spent|deducted|withdrawn|deposited|transferred|refunded|"#
            + #"reversed|paid|charged|purchased|autopaid|auto-?debited|money\s+transfer|"#
            + #"has\s+been\s+received|received\s+towards|without\s+otp)\b|"#
            + #"\b(?:sent|txn)\s+"#
            + currencyMarkerPattern
            + #"|"#
            + #"\bpayment\s+of\s+"#
            + currencyMarkerPattern
            + #".*\b(?:successful|received|completed)\b|"#
            + #"\btransaction\s+of\s+"#
            + currencyMarkerPattern
            + #".*\b(?:successful|completed)\b"#
            + #")"#
    )
    private static let gamingPromo = RegexPattern(
        #"\b(?:rummy|my11circle|dream11|junglee\s*rummy|mpl\s*pro|winzo)\b"#
    )
    private static let gamingSpamCue = RegexPattern(
        #"\b(?:bonus|win(?:ning)?|download|play|free|claim|offer|prize|jackpot)\b"#
    )
    private static let debitCompleted = RegexPattern(
        #"\b(?:debited|spent|deducted|withdrawn|paid|charged|purchased|autopaid|auto-?debited)\b"#
    )
    private static let collectOrMandateRequest = RegexPattern(
        #"(?:"#
            + #"\bhas\s+requested\s+(?:"#
            + currencyMarkerPattern
            + #"|\bmoney\b)|"#
            + #"\brequested\s+(?:"#
            + currencyMarkerPattern
            + #"\s*[\d.,]+|[\d.,]+\s*"#
            + currencyMarkerPattern
            + #")\s+from\s+you\b|"#
            + #"\bpayment\s+request\s+(?:of|for)\s+"#
            + currencyMarkerPattern
            + #"|"#
            + #"\bonce\s+approved,?\s*(?:money|the\s+amount)\s+will\s+be\s+debited\b|"#
            + #"\bon\s+approving\s+the\s+request\b|"#
            + #"\bupi[- ]mandate\s+request\b|"#
            + #"\bcollect\s+request\b"#
            + #")"#
    )
    private static let otpSameSentence160 = #"(?:\.(?!\s+[a-z])|[^.!?]){0,160}?"#
    private static let otpSameSentence80 = #"(?:\.(?!\s+[a-z])|[^.!?]){0,80}?"#
    private static let otpKeyword =
        #"\b(?:otp|one[- ]time[- ]password|verification\s+code|security\s+code|"#
        + #"login\s+code|auth(?:entication)?\s+code)\b"#
    private static let otpVerification = RegexPattern(
        #"(?:"#
            + otpKeyword
            + otpSameSentence160
            + #"(?:\b(?:is|for)\b|:)"#
            + otpSameSentence80
            + #"\b\d{4,8}\b|"#
            + otpKeyword
            + otpSameSentence80
            + #"\b\d{4,8}\b"#
            + otpSameSentence80
            + #"(?:\b(?:is|for)\b|:)|"#
            + #"\b\d{4,8}\b\s+is\s+(?:(?:your|the)\s+)?(?:otp|one[- ]time[- ]password|"#
            + #"verification\s+code|security\s+code|secret\s+code|pin|mpin)\b|"#
            + #"\botp\s*(?:is|:|-)\s*\d{4,8}\b|"#
            + #"\buse\s+(?:otp\s*)?\d{4,8}\s+(?:as|to)\b"#
            + #")"#
    )
    private static let telecomNotice = RegexPattern(
        #"(?:"#
            + #"\bdaily\s+data\s+quota\s+used\b|"#
            + #"\bhigh[- ]speed\s+data\b|"#
            + #"\bplan\s+has\s+expired\b|"#
            + #"प्लॅन\s+(?:समाप्त|लवकरच)|"#
            + #"कॉलरट्यून्स|"#
            + #"\bvi\s+super\s+hour\b|"#
            + #"\bvi\s+exclusive\b|"#
            + #"\bbinge\s+all\s+night\b|"#
            + #"\bcaller\s*tune\b|"#
            + #"\bmissed\s+call\s+alert\b|"#
            + #"\brecharge\s+(?:now|today|with\s+rs|your\s+(?:jio|vi|airtel))\b|"#
            + #"\bunlimited\s+pack\b.*\bexpir"#
            + #")"#
    )
    private static let brokerageEodReport = RegexPattern(
        #"(?:"#
            + #"\breported\s+your\s+fund\s+bal(?:ance)?\b|"#
            + #"\byour\s+traded\s+value\s+for\b.*national\s+stock\s+exchange|"#
            + #"\btotal\s+amount\s+payable\s+to\s+you\s+at\s+the\s+end\s+of\s+date\b"#
            + #")"#
    )
    private static let financialCue = RegexPattern(
        #"(?:"#
            + #"(?<![a-z])(?:rs\.?|"# + isoCodes + #")(?![a-z])|"#
            + #"(?<![a-z])(?:rm|fr\.)(?=\s*\d)|"#
            + #"(?<![a-z])kr(?=\s*\d)|"#
            + #"\brupees?\b|₹|\$|€|£|¥|₪|₩|₱|฿|₺|₫|zł|"#
            + #"\b(?:bank|a/c|acct|account|card|visa|mastercard|amex|discover|rupay|"#
            + #"upi|vpa|neft|imps|rtgs|nach|sepa|ach|wire|wallet|"#
            + #"paytm|phonepe|gpay|google\s*pay|apple\s*pay|samsung\s*(?:pay|wallet)|"#
            + #"monzo|revolut|wise|venmo|zelle|cash\s*app|paypal|simpl|slice|onecard|cred|apay|amazon\s*pay|"#
            + #"debited|credited|spent|paid|charged|purchase|purchased|deducted|withdrawn|"#
            + #"deposited|transferred|received|refund|reversed|txn|transaction|payment|bill|"#
            + #"emi|mandate|autopay|balance|salary|dividend|sip|redemption|payout|top[- ]?up)\b"#
            + #")"#
    )

    static func evaluate(_ body: String) -> Result {
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Result(decision: .exclude, reason: .empty)
        }
        let payload = payloadWithoutAppHeader(body)
        let payloadLines =
            payload
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let payloadSanitized = futureOrConditional.replacingMatches(in: payload, with: " ")
        if payloadLines.contains(where: { osSensitiveRedacted.matchesFull($0) })
            && !completedGuard.containsMatch(in: payloadSanitized)
        {
            return Result(decision: .exclude, reason: .osSensitiveRedacted)
        }
        if !hasDigit.containsMatch(in: body) {
            return Result(decision: .exclude, reason: .noDigits)
        }
        let sanitized = futureOrConditional.replacingMatches(in: body, with: " ")
        let hasCompleted = completedGuard.containsMatch(in: sanitized)
        if !hasCompleted
            && (notificationGroupSummary.matchesFull(payload)
                || (payloadLines.count >= 2
                    && payloadLines.last.map { notificationGroupSummary.matchesFull($0) } == true
                    && !currencyMarker.containsMatch(in: payload)))
        {
            return Result(decision: .exclude, reason: .notificationGroupSummary)
        }
        let isGamingSpam =
            gamingSpamCue.containsMatch(in: body)
            && !debitCompleted.containsMatch(in: sanitized)
        if gamingPromo.containsMatch(in: body) && (!hasCompleted || isGamingSpam) {
            return Result(decision: .exclude, reason: .gamingPromo)
        }
        if !hasCompleted && collectOrMandateRequest.containsMatch(in: body) {
            return Result(decision: .exclude, reason: .collectOrMandateRequest)
        }
        if !hasCompleted && otpVerification.containsMatch(in: body) {
            return Result(decision: .exclude, reason: .otpVerification)
        }
        if !hasCompleted && telecomNotice.containsMatch(in: body) {
            return Result(decision: .exclude, reason: .telecomNotice)
        }
        if brokerageEodReport.containsMatch(in: body) {
            return Result(decision: .exclude, reason: .brokerageEodReport)
        }
        if !financialCue.containsMatch(in: body) {
            return Result(decision: .exclude, reason: .noFinancialCue)
        }
        return Result(decision: .pass, reason: .eligible)
    }

    private static func payloadWithoutAppHeader(_ body: String) -> String {
        let stripped = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstMatch = leadingAppHeader.firstMatch(in: stripped) else {
            return stripped
        }
        return String(stripped[firstMatch.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

nonisolated private struct RegexPattern: @unchecked Sendable {
    private let expression: NSRegularExpression

    init(
        _ pattern: String,
        options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]
    ) {
        expression = try! NSRegularExpression(pattern: pattern, options: options)
    }

    func containsMatch(in value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.firstMatch(in: value, range: range) != nil
    }

    func matchesFull(_ value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = expression.firstMatch(in: value, range: range) else {
            return false
        }
        return match.range == range
    }

    func firstMatch(in value: String) -> Range<String.Index>? {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = expression.firstMatch(in: value, range: range) else {
            return nil
        }
        return Range(match.range, in: value)
    }

    func replacingMatches(in value: String, with template: String) -> String {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.stringByReplacingMatches(in: value, range: range, withTemplate: template)
    }
}
