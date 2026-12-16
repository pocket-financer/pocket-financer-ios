import Foundation

struct SmsParsedMoney: Equatable, Sendable {
    let minorUnits: Int64
    let currency: String
    let scale: Int
    let provenance: String
}

enum CurrencyProfileRegistry {
    nonisolated static let scales: [String: Int] = [
        "AED": 2, "AUD": 2, "BRL": 2, "CAD": 2, "CHF": 2,
        "CNY": 2, "CZK": 2, "DKK": 2, "EUR": 2, "GBP": 2,
        "HKD": 2, "HUF": 2, "IDR": 2, "ILS": 2, "INR": 2,
        "JPY": 0, "KRW": 0, "MXN": 2, "MYR": 2, "NOK": 2,
        "NZD": 2, "PHP": 2, "PLN": 2, "RON": 2, "SAR": 2,
        "SEK": 2, "SGD": 2, "THB": 2, "TRY": 2, "TWD": 2,
        "USD": 2, "VND": 0, "ZAR": 2,
    ]

    nonisolated static func parse(
        number: String,
        currency: String,
        provenance: String
    ) -> SmsParsedMoney? {
        let code = currency.uppercased()
        guard let scale = scales[code] else { return nil }
        guard let normalized = normalizeDecimalNumber(number, scale: scale) else { return nil }
        let pieces = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= 2, let whole = Int64(pieces[0]), whole >= 0 else { return nil }
        let fraction = pieces.count == 2 ? String(pieces[1]) : ""
        guard fraction.count <= scale, fraction.allSatisfy(\.isNumber) else { return nil }
        let padded = fraction + String(repeating: "0", count: scale - fraction.count)
        guard let multiplier = powerOfTen(scale),
            whole <= Int64.max / multiplier,
            let fractional = padded.isEmpty ? 0 : Int64(padded),
            whole * multiplier <= Int64.max - fractional
        else { return nil }
        let result = whole * multiplier + fractional
        guard result > 0 else { return nil }
        return SmsParsedMoney(
            minorUnits: result,
            currency: code,
            scale: scale,
            provenance: provenance
        )
    }

    nonisolated static func normalizeDecimalNumber(_ rawNumber: String, scale: Int) -> String? {
        var cleaned = rawNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = cleaned.replacingOccurrences(of: "\u{00A0}", with: "")
        cleaned = cleaned.replacingOccurrences(of: "\u{202F}", with: "")
        cleaned = cleaned.replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }

        let dotCount = cleaned.count { $0 == "." }
        let commaCount = cleaned.count { $0 == "," }

        if dotCount > 0 && commaCount > 0 {
            guard let lastDot = cleaned.lastIndex(of: "."),
                let lastComma = cleaned.lastIndex(of: ",")
            else { return nil }
            if lastComma > lastDot {
                // European: 1.250,50
                let withoutDots = cleaned.replacingOccurrences(of: ".", with: "")
                return withoutDots.replacingOccurrences(of: ",", with: ".")
            } else {
                // Anglo/Indian: 1,250.50 or 1,25,000.00
                return cleaned.replacingOccurrences(of: ",", with: "")
            }
        }

        if commaCount > 0 {
            if commaCount > 1 {
                // Multiple commas: thousands grouping (1,250,000 or 1,25,000)
                return cleaned.replacingOccurrences(of: ",", with: "")
            }
            let parts = cleaned.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let trailing = parts[1]
            if scale > 0 && (1...scale).contains(trailing.count) {
                return "\(parts[0]).\(trailing)"
            }
            return cleaned.replacingOccurrences(of: ",", with: "")
        }

        if dotCount > 1 {
            // Multiple dots: thousands grouping (1.250.000)
            return cleaned.replacingOccurrences(of: ".", with: "")
        }

        return cleaned
    }

    nonisolated static func parseGlobalMoney(
        text: String,
        explicitCurrencyCode: String? = nil,
        fallbackCurrency: String = PrimaryCurrencySettings.currentCode,
        provenance: String = "global_money_parser"
    ) -> SmsParsedMoney? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let resolvedCurrency =
            detectCurrencyCode(in: explicitCurrencyCode)
            ?? detectCurrencyCode(in: trimmed)
            ?? detectCurrencyCode(in: fallbackCurrency)
            ?? "USD"
        let pattern = #"(?<![\w])(?:\d{1,3}(?:[.,\s\u00A0\u202F]\d{2,3})+|\d+)(?:[.,]\d{1,3})?(?![\w])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        let matches = regex.matches(in: trimmed, range: range)
        guard matches.count == 1, let valueRange = Range(matches[0].range, in: trimmed) else {
            return nil
        }
        return parse(
            number: String(trimmed[valueRange]),
            currency: resolvedCurrency,
            provenance: provenance
        )
    }

    nonisolated static func detectCurrencyCode(
        in rawText: String?,
        primaryCurrency: String
    ) -> String? {
        guard let rawText else { return nil }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let upperPrimary = primaryCurrency.uppercased()
        if trimmed == "$" {
            let dollarSet: Set<String> = ["USD", "AUD", "CAD", "SGD", "HKD", "NZD", "MXN", "TWD"]
            return dollarSet.contains(upperPrimary) ? upperPrimary : "USD"
        }
        if trimmed == "¥" {
            return ["JPY", "CNY"].contains(upperPrimary) ? upperPrimary : "JPY"
        }
        if trimmed.lowercased() == "kr" {
            return ["SEK", "NOK", "DKK"].contains(upperPrimary) ? upperPrimary : nil
        }
        return detectCurrencyCode(in: rawText)
    }

    nonisolated static func detectCurrencyCode(in rawText: String?) -> String? {
        guard let rawText else { return nil }
        let normalized = rawText.precomposedStringWithCompatibilityMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        let upper = normalized.uppercased()

        if scales[upper] != nil {
            return upper
        }

        if let codeRegex = try? NSRegularExpression(pattern: #"\b([A-Za-z]{3})\b"#) {
            let range = NSRange(upper.startIndex..<upper.endIndex, in: upper)
            for match in codeRegex.matches(in: upper, range: range) {
                if let tokenRange = Range(match.range(at: 1), in: upper) {
                    let candidate = String(upper[tokenRange])
                    if scales[candidate] != nil {
                        return candidate
                    }
                }
            }
        }

        let orderedMarkers: [(pattern: String, code: String)] = [
            (#"(?<![A-Za-z])(?:S\$)"#, "SGD"),
            (#"(?<![A-Za-z])(?:A\$|AU\$)"#, "AUD"),
            (#"(?<![A-Za-z])(?:C\$|CA\$)"#, "CAD"),
            (#"(?<![A-Za-z])(?:HK\$)"#, "HKD"),
            (#"(?<![A-Za-z])(?:NZ\$)"#, "NZD"),
            (#"(?<![A-Za-z])(?:NT\$)"#, "TWD"),
            (#"(?<![A-Za-z])(?:MX\$)"#, "MXN"),
            (#"(?<![A-Za-z])(?:R\$)"#, "BRL"),
            (#"(?<![A-Za-z])(?:Fr\.?)(?![A-Za-z])"#, "CHF"),
            (#"(?<![A-Za-z])(?:Rs\.?)(?![A-Za-z])"#, "INR"),
            (#"(?<![A-Za-z])(?:RM)(?![A-Za-z\d])"#, "MYR"),
            (#"(?<![A-Za-z])(?:Rp)(?![A-Za-z\d])"#, "IDR"),
            (#"(?<![A-Za-z])(?:Kč)"#, "CZK"),
            (#"(?<![A-Za-z])(?:zł)"#, "PLN"),
            (#"₹"#, "INR"),
            (#"€"#, "EUR"),
            (#"£"#, "GBP"),
            (#"¥"#, "JPY"),
            (#"₩"#, "KRW"),
            (#"₫"#, "VND"),
            (#"฿"#, "THB"),
            (#"₱"#, "PHP"),
            (#"₺"#, "TRY"),
            (#"₪"#, "ILS"),
            (#"\$"#, "USD"),
        ]

        for (pattern, code) in orderedMarkers
        where normalized.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return code
        }

        return nil
    }

    private nonisolated static func powerOfTen(_ scale: Int) -> Int64? {
        (0..<scale).reduce(Optional(Int64(1))) { value, _ in
            value.flatMap { $0 <= Int64.max / 10 ? $0 * 10 : nil }
        }
    }
}
