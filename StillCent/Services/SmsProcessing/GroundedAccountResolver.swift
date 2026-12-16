import Foundation
import SwiftData

enum SmsAccountResolution: Equatable, Sendable {
    case missing
    case unresolved
    case ambiguous(accountIDs: [UUID])
    case unique(accountID: UUID)
}

nonisolated struct GroundedAccountResolver {
    let context: ModelContext

    func resolve(_ sourceGroundedIdentifier: String?) throws -> SmsAccountResolution {
        guard let sourceGroundedIdentifier else { return .missing }
        guard let normalized = SmsExtractorNormalizer.normalizedAliasKey(for: sourceGroundedIdentifier) else {
            return .unresolved
        }
        let aliasHash = CanonicalJSON.sha256(normalized)
        let confirmed = true
        let scope = "owned_account_v1"
        let aliases = try context.fetch(
            FetchDescriptor<SmsAccountAlias>(
                predicate: #Predicate {
                    $0.normalizedAliasHash == aliasHash
                        && $0.confirmedByUser == confirmed
                        && $0.matchingScopeRawValue == scope
                })
        )
        let existingAccountIDs = Set(try context.fetch(FetchDescriptor<Account>()).map(\.id))
        let accountIDs = Array(Set(aliases.map(\.accountID)).intersection(existingAccountIDs)).sorted {
            $0.uuidString < $1.uuidString
        }
        return switch accountIDs.count {
        case 0: .unresolved
        case 1: .unique(accountID: accountIDs[0])
        default: .ambiguous(accountIDs: accountIDs)
        }
    }

    func resolveOrCreate(
        reference sourceGroundedIdentifier: String?,
        sourceApplication: String?,
        sender: String,
        rawBody: String = "",
        allowsAutomaticAccountCreation: Bool = true,
        allowsSourceAppAccountFallback: Bool = true,
        now: Date = .now
    ) throws -> SmsAccountResolution {
        if let sourceGroundedIdentifier,
            !sourceGroundedIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            let existingResolution = try resolve(sourceGroundedIdentifier)
            switch existingResolution {
            case .unique, .ambiguous:
                return existingResolution
            case .missing:
                break
            case .unresolved:
                guard allowsAutomaticAccountCreation else { return .unresolved }
                guard let normalized = SmsExtractorNormalizer.normalizeAccount(sourceGroundedIdentifier) else {
                    return .unresolved
                }
                if normalized.hasPrefix("app:") {
                    guard allowsSourceAppAccountFallback else { return .unresolved }
                    let rawAppName = String(normalized.dropFirst(4))
                    let displayName =
                        Self.resolvedPaymentAppName(sourceApplication: sourceApplication)
                        ?? Self.resolvedPaymentAppName(sourceApplication: rawAppName)
                        ?? rawAppName.capitalized
                    return try resolveOrCreateAppAccount(displayName: displayName, now: now)
                }
                let created = try createSpecificAccount(
                    normalizedReference: normalized,
                    sourceApplication: sourceApplication,
                    sender: sender,
                    rawBody: rawBody,
                    now: now
                )
                return .unique(accountID: created.id)
            }
        }

        if allowsSourceAppAccountFallback,
            let appDisplayName = Self.resolvedPaymentAppName(sourceApplication: sourceApplication)
        {
            return try resolveOrCreateAppAccount(displayName: appDisplayName, now: now)
        }

        return .missing
    }

    func resolveOrCreateWalletPass(
        cardOrPassName: String?,
        now: Date = .now
    ) throws -> Account {
        let trimmed = cardOrPassName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let displayName = trimmed.isEmpty ? "Apple Wallet" : trimmed
        let normalizedKey = SmsExtractorNormalizer.normalizeText(displayName)
        let aliasKey = "wallet_pass:\(normalizedKey)"
        let aliasHash = CanonicalJSON.sha256(aliasKey)
        let confirmed = true
        let scope = "owned_account_v1"

        let aliases = try context.fetch(
            FetchDescriptor<SmsAccountAlias>(
                predicate: #Predicate {
                    $0.normalizedAliasHash == aliasHash
                        && $0.confirmedByUser == confirmed
                        && $0.matchingScopeRawValue == scope
                }
            )
        )
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let accountsByID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        if let matchedAlias = aliases.first(where: { accountsByID[$0.accountID] != nil }),
            let existing = accountsByID[matchedAlias.accountID]
        {
            return existing
        }

        // Also check suffix match if the pass name includes trailing 4 digits (e.g. "Sapphire 1234").
        if let extractedRef = SmsExtractorNormalizer.normalizeAccount(displayName),
            !extractedRef.contains("@"),
            let existingBySuffix = accounts.first(where: {
                $0.suffix?.suffix(4) == extractedRef.suffix(4)
            })
        {
            return existingBySuffix
        }

        let created = Account(
            id: deterministicUUID("wallet_pass\0\(aliasHash)"),
            name: displayName,
            bank: displayName,
            kind: .card,
            accountKind: .walletPass,
            suffix: SmsExtractorNormalizer.normalizeAccount(displayName).flatMap {
                $0.contains("@") ? nil : $0
            },
            now: now
        )
        context.insert(created)
        context.insert(
            SmsAccountAlias(
                id: deterministicUUID("alias\0\(aliasHash)"),
                accountID: created.id,
                normalizedAliasHash: aliasHash,
                aliasKind: "wallet_pass",
                matchingScope: scope,
                confirmedByUser: true,
                createdAt: now
            )
        )
        return created
    }

    private func resolveOrCreateAppAccount(
        displayName: String,
        now: Date
    ) throws -> SmsAccountResolution {
        let normalizedApp = SmsExtractorNormalizer.normalizeText(displayName)
        let aliasKey = "app:\(normalizedApp)"
        let aliasHash = CanonicalJSON.sha256(aliasKey)
        let confirmed = true
        let scope = "owned_account_v1"

        let aliases = try context.fetch(
            FetchDescriptor<SmsAccountAlias>(
                predicate: #Predicate {
                    $0.normalizedAliasHash == aliasHash
                        && $0.confirmedByUser == confirmed
                        && $0.matchingScopeRawValue == scope
                }
            )
        )
        let liveIDs = Set(try context.fetch(FetchDescriptor<Account>()).map(\.id))
        let matchedIDs = Array(Set(aliases.map(\.accountID)).intersection(liveIDs)).sorted {
            $0.uuidString < $1.uuidString
        }
        if matchedIDs.count == 1 {
            return .unique(accountID: matchedIDs[0])
        }
        if matchedIDs.count > 1 {
            return .ambiguous(accountIDs: matchedIDs)
        }

        let created = Account(
            id: deterministicUUID("payment_app\0\(aliasHash)"),
            name: displayName,
            bank: displayName,
            kind: .account,
            accountKind: .paymentApp,
            suffix: nil,
            now: now
        )
        context.insert(created)
        context.insert(
            SmsAccountAlias(
                id: deterministicUUID("alias\0\(aliasHash)"),
                accountID: created.id,
                normalizedAliasHash: aliasHash,
                aliasKind: "app",
                matchingScope: scope,
                confirmedByUser: true,
                createdAt: now
            )
        )
        try context.save()
        return .unique(accountID: created.id)
    }

    private func createSpecificAccount(
        normalizedReference: String,
        sourceApplication: String?,
        sender: String,
        rawBody: String,
        now: Date
    ) throws -> Account {
        let isVPA = normalizedReference.contains("@")
        let aliasKind = isVPA ? "vpa" : "suffix"
        let aliasHash = CanonicalJSON.sha256("\(aliasKind):\(normalizedReference)")
        let scope = "owned_account_v1"
        let institution = Self.inferredInstitutionName(
            sender: sender,
            sourceApplication: sourceApplication,
            rawBody: rawBody
        )
        let isCard = rawBody.range(of: #"\bcard\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let resolutionKind: AccountResolutionKind = isVPA ? .vpa : (isCard ? .card : .bankAccount)

        let displayName: String
        if isVPA {
            displayName = institution.isEmpty ? "UPI \(normalizedReference)" : "\(institution) \(normalizedReference)"
        } else {
            let prefix = institution.isEmpty ? (isCard ? "Card" : "Account") : institution
            displayName = "\(prefix) ••\(normalizedReference.suffix(4))"
        }

        let created = Account(
            id: deterministicUUID("account\0\(scope)\0\(aliasKind)\0\(aliasHash)"),
            name: displayName,
            bank: institution.isEmpty ? "Bank" : institution,
            kind: resolutionKind.legacyKind,
            accountKind: resolutionKind,
            suffix: isVPA ? nil : normalizedReference,
            now: now
        )
        context.insert(created)
        context.insert(
            SmsAccountAlias(
                id: deterministicUUID("alias\0\(scope)\0\(aliasKind)\0\(aliasHash)"),
                accountID: created.id,
                normalizedAliasHash: aliasHash,
                aliasKind: aliasKind,
                matchingScope: scope,
                confirmedByUser: true,
                createdAt: now
            )
        )
        try context.save()
        return created
    }

    nonisolated static func resolvedPaymentAppName(sourceApplication: String?) -> String? {
        guard let raw = sourceApplication?.trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else { return nil }
        let lowered = raw.lowercased()
        let ignored: Set<String> = [
            "messages",
            "sms",
            "stillcent",
            "still cent",
            "com.apple.mobilesms",
            "tests",
        ]
        if ignored.contains(lowered)
            || lowered.hasPrefix("com.stillcent.")
            || lowered.hasPrefix("dev.stillcent.")
        {
            return nil
        }
        if let entry = try? SmsContractAssets.appCatalog().matchingEntry(sourceApplication: raw) {
            return entry.displayName
        }
        return raw
    }

    nonisolated static func inferredInstitutionName(
        sender: String,
        sourceApplication: String?,
        rawBody: String
    ) -> String {
        if let appName = resolvedPaymentAppName(sourceApplication: sourceApplication),
            !["apple wallet", "google wallet", "samsung wallet"].contains(appName.lowercased())
        {
            return appName
        }
        let senderMap: [(pattern: String, label: String)] = [
            ("HDFC", "HDFC"),
            ("ICICI", "ICICI"),
            ("SBI", "SBI"),
            ("AXIS", "Axis"),
            ("KOTAK", "Kotak"),
            ("AMEX", "Amex"),
            ("CHASE", "Chase"),
            ("CITI", "Citi"),
            ("HSBC", "HSBC"),
            ("MONZO", "Monzo"),
            ("REVOLUT", "Revolut"),
            ("WISE", "Wise"),
            ("BARCLAY", "Barclays"),
            ("BOFA", "Bank of America"),
            ("WELLS", "Wells Fargo"),
            ("CAPITAL", "Capital One"),
            ("IDFC", "IDFC"),
            ("INDUS", "IndusInd"),
            ("YESB", "Yes Bank"),
        ]
        let upperSender = sender.uppercased()
        for (pattern, label) in senderMap where upperSender.contains(pattern) {
            return label
        }
        let upperBody = rawBody.uppercased()
        for (pattern, label) in senderMap where upperBody.contains(pattern) {
            return label
        }
        return ""
    }

    private func deterministicUUID(_ seed: String) -> UUID {
        let hex = CanonicalJSON.sha256(seed)
        let value =
            "\(hex.prefix(8))-\(hex.dropFirst(8).prefix(4))-\(hex.dropFirst(12).prefix(4))-"
            + "\(hex.dropFirst(16).prefix(4))-\(hex.dropFirst(20).prefix(12))"
        return UUID(uuidString: value) ?? UUID()
    }
}
