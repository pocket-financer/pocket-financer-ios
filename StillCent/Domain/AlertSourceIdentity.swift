import CryptoKit
import Foundation

enum AlertSourceIdentity {
    static let connector = "ios_shortcuts"

    nonisolated static func normalizedSender(_ sender: String) -> String {
        sender.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(with: Locale(identifier: "en_US_POSIX"))
    }

    nonisolated static func isSelfNotification(
        sourceApplication: String?,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> Bool {
        guard let raw = sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        let folded = raw.lowercased()
        if folded == "stillcent" || folded == "still cent" {
            return true
        }
        if let bundleID = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            !bundleID.isEmpty,
            folded == bundleID
        {
            return true
        }
        return false
    }

    nonisolated static func resolveSourceChannel(
        sourceApplication: String?,
        title: String? = nil,
        subtitle: String? = nil,
        origin: AlertOrigin = .shortcut,
        explicitChannel: AlertSourceChannel? = nil
    ) -> AlertSourceChannel {
        if let explicitChannel {
            return explicitChannel
        }
        let app = sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let loweredApp = app.lowercased()
        let hasTitle = !(title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasSubtitle = !(subtitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if origin == .manual && (app.isEmpty || loweredApp == "stillcent" || loweredApp == "still cent") {
            return .manual
        }
        if (app.isEmpty || loweredApp == "messages" || loweredApp == "sms") && !hasTitle && !hasSubtitle {
            return .sms
        }
        if ["mail", "gmail", "outlook", "spark", "yahoo mail", "proton mail", "apple mail"].contains(loweredApp)
            || loweredApp.contains(".mail")
            || loweredApp.contains("gmail")
        {
            return .emailNotification
        }
        return .appNotification
    }

    nonisolated static func canonicalAlertBody(
        body: String,
        title: String? = nil,
        subtitle: String? = nil,
        sourceApplication: String? = nil,
        channel: AlertSourceChannel
    ) -> String {
        guard channel == .appNotification || channel == .emailNotification else {
            return body
        }
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else { return body }

        let trimmedApp = sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // Preserve already-canonicalized "[App]\n..." payloads without double-wrapping.
        if trimmedBody.hasPrefix("["),
            let newlineIndex = trimmedBody.firstIndex(of: "\n"),
            trimmedBody[..<newlineIndex].hasSuffix("]")
        {
            return body
        }

        var lines: [String] = []
        if !trimmedApp.isEmpty {
            lines.append("[\(trimmedApp)]")
        }
        if !trimmedTitle.isEmpty && trimmedTitle != trimmedBody {
            lines.append(trimmedTitle)
        }
        if !trimmedSubtitle.isEmpty && trimmedSubtitle != trimmedTitle && trimmedSubtitle != trimmedBody {
            lines.append(trimmedSubtitle)
        }
        lines.append(body)
        return lines.joined(separator: "\n")
    }

    static func fingerprint(
        sender: String,
        body: String,
        receivedAt: Date,
        sourceApplication: String?
    ) -> String {
        sha256(
            lengthDelimited([
                connector,
                normalizedSender(sender),
                body,
                String(Int64(receivedAt.timeIntervalSince1970 * 1_000)),
                sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            ])
        )
    }

    /// A sender-independent digest used only to coalesce overlapping Shortcuts automations.
    ///
    /// Sender labels are optional, carrier-dependent metadata. Canonically equivalent
    /// Unicode and the line-ending variants Shortcuts may produce must identify the same
    /// alert without changing the exact evidence retained in `InboxAlert.rawBody`.
    static func contentDigest(sender _: String, body: String) -> String {
        sha256(lengthDelimited([normalizedBodyForDeduplication(body)]))
    }

    static func normalizedBodyForDeduplication(_ body: String) -> String {
        body.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func opaqueCandidateKey(sourceIdentity: String) -> String {
        "alert_" + sha256(lengthDelimited([connector, "fallback:\(sourceIdentity)"]))
    }

    static func lengthDelimited(_ values: [String]) -> Data {
        var output = Data()
        for value in values {
            let bytes = Data(value.utf8)
            var length = UInt32(bytes.count).bigEndian
            withUnsafeBytes(of: &length) { output.append(contentsOf: $0) }
            output.append(bytes)
        }
        return output
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
