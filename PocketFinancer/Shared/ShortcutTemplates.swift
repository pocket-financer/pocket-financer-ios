import Foundation

/// The single place to paste the iCloud Share links created on an iOS 27+ iPhone running
/// `com.manisharadwad.pocketfinancer`. Leave a link `nil` until it is published; any `nil`
/// template gracefully falls back to manual setup steps.
nonisolated enum ShortcutTemplateLinks {
    /// Template 1: Apple Pay (`Wallet` trigger -> `Import Wallet Transaction`).
    static let applePayURLString: String? =
        "https://www.icloud.com/shortcuts/9a2e98a73bca4ba08c6c3e4261b7f227"

    /// Template 2: App Notifications (`Notification` trigger -> `Import Transaction Alert`, iOS 27+).
    static let appNotificationsURLString: String? =
        "https://www.icloud.com/shortcuts/8182a97ca2d74c9b9b5cec0a9122451f"

    /// Template 3: Bank SMS (`Message` trigger -> `Import Transaction Alert`).
    /// Apple Shortcuts joins multiple Message criteria with AND, so each currency token uses its own shortcut.
    static let bankSMSINRURLString: String? =
        "https://www.icloud.com/shortcuts/816fd32001614fb795279562690b0f8b"
    static let bankSMSRsURLString: String? =
        "https://www.icloud.com/shortcuts/d6afe14aa1fe4118b8d73c1f36292b95"
    static let bankSMSRupeeURLString: String? =
        "https://www.icloud.com/shortcuts/1900536b5c8942aa999962dc0aa9f035"

    static let bankSMSVariantConfigs: [(id: String, badgeLabel: String, urlString: String?)] = [
        ("bank-sms-inr", "INR", bankSMSINRURLString),
        ("bank-sms-rs", "Rs", bankSMSRsURLString),
        ("bank-sms-rupee", "₹", bankSMSRupeeURLString),
    ]

    static func urlString(for kind: ShortcutTemplateKind) -> String? {
        switch kind {
        case .applePay:
            applePayURLString
        case .appNotifications:
            appNotificationsURLString
        case .bankSMS:
            bankSMSINRURLString
        }
    }

    static func installOptions(for kind: ShortcutTemplateKind) -> [ShortcutInstallOption] {
        switch kind {
        case .applePay, .appNotifications:
            guard let url = validatedURL(from: urlString(for: kind)) else { return [] }
            return [ShortcutInstallOption(id: kind.id, badgeLabel: nil, url: url)]
        case .bankSMS:
            return bankSMSVariantConfigs.compactMap { config in
                guard let url = validatedURL(from: config.urlString) else { return nil }
                return ShortcutInstallOption(id: config.id, badgeLabel: config.badgeLabel, url: url)
            }
        }
    }

    /// Accepts only `https://www.icloud.com/shortcuts/<token>` and `https://icloud.com/shortcuts/<token>`.
    static func validatedURL(from raw: String?) -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        guard raw.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        guard let components = URLComponents(string: raw) else { return nil }
        guard components.scheme == "https",
            let host = components.host?.lowercased(),
            host == "www.icloud.com" || host == "icloud.com",
            components.user == nil,
            components.password == nil,
            components.port == nil,
            components.query == nil,
            components.fragment == nil
        else {
            return nil
        }
        let segments = components.path.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count == 3 || (segments.count == 4 && segments[3].isEmpty),
            segments[0].isEmpty,
            segments[1] == "shortcuts"
        else {
            return nil
        }
        let token = segments[2]
        guard !token.isEmpty,
            token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else {
            return nil
        }
        return components.url
    }
}

/// Injectable OS capability resolver. It never references an iOS 27 SDK symbol, so both the
/// iOS 26 and iOS 27 paths are unit-testable on any supported simulator.
nonisolated struct ShortcutPlatformCapabilities: Equatable, Sendable {
    static let notificationTriggerMajorVersion = 27

    let osMajorVersion: Int

    init(osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion) {
        self.osMajorVersion = osMajorVersion
    }

    var supportsNotificationTrigger: Bool { osMajorVersion >= Self.notificationTriggerMajorVersion }
    var supportsShareableAutomations: Bool { osMajorVersion >= Self.notificationTriggerMajorVersion }

    static var current: ShortcutPlatformCapabilities {
        #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if let index = args.firstIndex(of: "--ui-testing-ios-major-version"),
                args.indices.contains(index + 1),
                let override = Int(args[index + 1])
            {
                return ShortcutPlatformCapabilities(osMajorVersion: override)
            }
        #endif
        return ShortcutPlatformCapabilities()
    }
}

nonisolated enum ShortcutTemplateTint: String, Sendable {
    case vermilion
    case green
    case amber
}

nonisolated enum ShortcutTemplateKind: String, CaseIterable, Identifiable, Sendable {
    case applePay = "apple-pay"
    case appNotifications = "app-notifications"
    case bankSMS = "bank-sms"

    var id: String { rawValue }
}

nonisolated struct ShortcutInstallOption: Identifiable, Equatable, Sendable {
    let id: String
    let badgeLabel: String?
    let url: URL
}

nonisolated struct ShortcutTemplate: Identifiable, Equatable, Sendable {
    let kind: ShortcutTemplateKind
    let installOptions: [ShortcutInstallOption]

    var iCloudURL: URL? { installOptions.first?.url }

    init(kind: ShortcutTemplateKind, installOptions: [ShortcutInstallOption]) {
        self.kind = kind
        self.installOptions = installOptions
    }

    init(kind: ShortcutTemplateKind, iCloudURL: URL?) {
        let options = iCloudURL.map { [ShortcutInstallOption(id: kind.id, badgeLabel: nil, url: $0)] } ?? []
        self.init(kind: kind, installOptions: options)
    }

    init(kind: ShortcutTemplateKind) {
        self.init(kind: kind, installOptions: ShortcutTemplateLinks.installOptions(for: kind))
    }

    var id: String { kind.id }

    var title: String {
        switch kind {
        case .applePay:
            "Apple Pay"
        case .appNotifications:
            "App Notifications"
        case .bankSMS:
            "Bank SMS"
        }
    }

    var eyebrow: String {
        switch kind {
        case .applePay:
            "TRANSACTION TRIGGER"
        case .appNotifications:
            "NOTIFICATION TRIGGER"
        case .bankSMS:
            "MESSAGE TRIGGER"
        }
    }

    var subtitle: String {
        switch kind {
        case .applePay:
            "Capture every Apple Pay tap with its amount, merchant, and card."
        case .appNotifications:
            "Capture banking, UPI, and wallet notifications from the apps you choose."
        case .bankSMS:
            "Capture bank text messages that match the keywords you choose."
        }
    }

    var symbolName: String {
        switch kind {
        case .applePay:
            "wave.3.right.circle"
        case .appNotifications:
            "bell.badge"
        case .bankSMS:
            "message"
        }
    }

    var tint: ShortcutTemplateTint {
        switch kind {
        case .applePay:
            .vermilion
        case .appNotifications:
            .green
        case .bankSMS:
            .amber
        }
    }

    var minimumIOSMajorVersion: Int {
        switch kind {
        case .applePay, .bankSMS:
            26
        case .appNotifications:
            27
        }
    }

    func isSupported(on capabilities: ShortcutPlatformCapabilities) -> Bool {
        capabilities.osMajorVersion >= minimumIOSMajorVersion
    }

    func canUseOneTapInstall(on capabilities: ShortcutPlatformCapabilities) -> Bool {
        capabilities.supportsShareableAutomations && !installOptions.isEmpty
    }

    var postImportChecklist: [String] {
        [
            "Open the imported shortcut and toggle Automation ON on the trigger card.",
            "Choose your \(selectionNoun), keep Notify OFF, and keep Show When Run OFF on the Pocket Financer action.",
            "Allow running when locked if offered, and tap Always Allow if prompted on the first run.",
        ]
    }

    func manualSteps(for capabilities: ShortcutPlatformCapabilities) -> [String] {
        if capabilities.supportsShareableAutomations {
            ios27ManualSteps
        } else {
            ios26ManualSteps
        }
    }

    private var ios27ManualSteps: [String] {
        switch kind {
        case .applePay:
            [
                "Create a New Shortcut, open the Automation category, and add Wallet (Apps -> Wallet).",
                "Select your cards or passes, keep Automation ON, and toggle Notify OFF.",
                "Add Pocket Financer -> Import Wallet Transaction and tap (⌄) to expand all fields.",
                "Map Amount, Merchant, and Card or Pass from Shortcut Input, and toggle Show When Run OFF.",
            ]
        case .appNotifications:
            [
                "Create a New Shortcut, open the Automation category, and add Notification (Apps -> Notification).",
                "Select your banking, UPI, or wallet apps, keep Automation ON, and toggle Notify OFF.",
                "Add Pocket Financer -> Import Transaction Alert and tap (⌄) to expand all fields.",
                "Map Notification Body, Title, Subtitle, and App Name, and toggle Show When Run OFF.",
            ]
        case .bankSMS:
            [
                "Create a New Shortcut, open the Automation category, and add Message (Communication -> Message).",
                "Set a keyword such as debited, keep Automation ON, and toggle Notify OFF.",
                "Add Pocket Financer -> Import Transaction Alert and tap (⌄) to expand all fields.",
                "Map Message Body to Shortcut Input Content, and toggle Show When Run OFF.",
            ]
        }
    }

    private var ios26ManualSteps: [String] {
        switch kind {
        case .applePay:
            [
                "In Shortcuts, open the Automation tab, tap New Automation, and choose Transaction.",
                "Select your cards, choose Run Immediately, and tap New Blank Automation.",
                "Add Pocket Financer -> Import Wallet Transaction and tap (⌄) to expand all fields.",
                "Map Amount, Merchant, and Card or Pass from Shortcut Input, and toggle Show When Run OFF.",
            ]
        case .appNotifications:
            ios27ManualSteps
        case .bankSMS:
            [
                "In Shortcuts, open the Automation tab, tap New Automation, and choose Message.",
                "Set a keyword such as debited, choose Run Immediately, and tap New Blank Automation.",
                "Add Pocket Financer -> Import Transaction Alert and tap (⌄) to expand all fields.",
                "Map Message Body to Shortcut Input Content, and toggle Show When Run OFF.",
            ]
        }
    }

    private var selectionNoun: String {
        switch kind {
        case .applePay:
            "cards or passes"
        case .appNotifications:
            "banking, UPI, or wallet apps"
        case .bankSMS:
            "SMS keyword"
        }
    }

    static func ordered(for capabilities: ShortcutPlatformCapabilities) -> [ShortcutTemplate] {
        orderedKinds(for: capabilities).map { ShortcutTemplate(kind: $0) }
    }

    static func orderedKinds(for capabilities: ShortcutPlatformCapabilities) -> [ShortcutTemplateKind] {
        if capabilities.supportsNotificationTrigger {
            [.applePay, .appNotifications, .bankSMS]
        } else {
            [.applePay, .bankSMS, .appNotifications]
        }
    }
}

nonisolated struct ShortcutChannelConnectionStatus: Equatable, Sendable {
    let kind: ShortcutTemplateKind
    let alertCount: Int
    let lastReceivedAt: Date?

    var isConnected: Bool { alertCount > 0 }

    static func empty(_ kind: ShortcutTemplateKind) -> ShortcutChannelConnectionStatus {
        ShortcutChannelConnectionStatus(kind: kind, alertCount: 0, lastReceivedAt: nil)
    }
}

/// Privacy-safe summary of which Shortcuts channels have delivered at least one alert.
/// It reads only origin, channel, and creation time, which survive body-free tombstones.
nonisolated struct ShortcutConnectionSnapshot: Equatable, Sendable {
    static let empty = ShortcutConnectionSnapshot(counts: [:], latest: [:])

    private let statuses: [ShortcutTemplateKind: ShortcutChannelConnectionStatus]

    private init(counts: [ShortcutTemplateKind: Int], latest: [ShortcutTemplateKind: Date]) {
        var built: [ShortcutTemplateKind: ShortcutChannelConnectionStatus] = [:]
        for kind in ShortcutTemplateKind.allCases {
            built[kind] = ShortcutChannelConnectionStatus(
                kind: kind,
                alertCount: counts[kind] ?? 0,
                lastReceivedAt: latest[kind]
            )
        }
        statuses = built
    }

    @MainActor
    init(alerts: [InboxAlert]) {
        var counts: [ShortcutTemplateKind: Int] = [:]
        var latest: [ShortcutTemplateKind: Date] = [:]
        for alert in alerts where alert.originRawValue == AlertOrigin.shortcut.rawValue {
            guard let kind = Self.templateKind(for: alert.sourceChannel) else { continue }
            counts[kind, default: 0] += 1
            if let current = latest[kind], current >= alert.createdAt { continue }
            latest[kind] = alert.createdAt
        }
        self.init(counts: counts, latest: latest)
    }

    func status(for kind: ShortcutTemplateKind) -> ShortcutChannelConnectionStatus {
        statuses[kind] ?? .empty(kind)
    }

    var connectedKinds: [ShortcutTemplateKind] {
        ShortcutTemplateKind.allCases.filter { status(for: $0).isConnected }
    }

    var connectedChannelCount: Int { connectedKinds.count }
    var isAnyChannelConnected: Bool { connectedChannelCount > 0 }

    private nonisolated static func templateKind(for channel: AlertSourceChannel) -> ShortcutTemplateKind? {
        switch channel {
        case .walletTap:
            .applePay
        case .appNotification, .emailNotification:
            .appNotifications
        case .sms:
            .bankSMS
        case .manual:
            nil
        }
    }
}
