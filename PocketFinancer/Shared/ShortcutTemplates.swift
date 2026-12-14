import Foundation

/// The single place to paste the iCloud Share links created on an iOS 27+ iPhone running
/// `com.manisharadwad.pocketfinancer`. Leave a link `nil` until it is published; any `nil`
/// template gracefully falls back to manual setup steps.
nonisolated enum ShortcutTemplateLinks {
    /// Template 1: Apple Pay (`Transaction` trigger -> `Import Wallet Transaction`).
    static let applePayURLString: String? = nil

    /// Template 2: App Notifications (`Notification` trigger -> `Import Transaction Alert`, iOS 27+).
    static let appNotificationsURLString: String? = nil

    /// Template 3: Bank SMS (`Message` trigger -> `Import Transaction Alert`).
    static let bankSMSURLString: String? = nil

    static func urlString(for kind: ShortcutTemplateKind) -> String? {
        switch kind {
        case .applePay:
            applePayURLString
        case .appNotifications:
            appNotificationsURLString
        case .bankSMS:
            bankSMSURLString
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

nonisolated struct ShortcutTemplate: Identifiable, Equatable, Sendable {
    let kind: ShortcutTemplateKind
    let iCloudURL: URL?

    init(kind: ShortcutTemplateKind, iCloudURL: URL?) {
        self.kind = kind
        self.iCloudURL = iCloudURL
    }

    init(kind: ShortcutTemplateKind) {
        let configured = ShortcutTemplateLinks.urlString(for: kind)
        self.init(kind: kind, iCloudURL: ShortcutTemplateLinks.validatedURL(from: configured))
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
        capabilities.supportsShareableAutomations && iCloudURL != nil
    }

    var postImportChecklist: [String] {
        [
            "Open the imported automation in Shortcuts and toggle it ON.",
            "Choose your \(selectionNoun) and confirm Run Immediately.",
            "Enable Allow Running When Locked, then tap Always Allow on the first run.",
        ]
    }

    var manualSteps: [String] {
        switch kind {
        case .applePay:
            [
                "In Shortcuts, open Automation and tap New Automation, then choose Transaction.",
                "Select your cards and choose Run Immediately.",
                "Add Pocket Financer > Import Wallet Transaction.",
                "Map Amount, Merchant, and Card or Pass from the Shortcut Input.",
            ]
        case .appNotifications:
            [
                "In Shortcuts, open Automation and tap New Automation, then choose Notification.",
                "Select your banking, UPI, or wallet apps and choose Run Immediately.",
                "Add Pocket Financer > Import Transaction Alert.",
                "Map Notification Body, Title, Subtitle, and App Name from the Shortcut Input.",
            ]
        case .bankSMS:
            [
                "In Shortcuts, open Automation and tap New Automation, then choose Message.",
                "Set a keyword such as debited and choose Run Immediately.",
                "Add Pocket Financer > Import Transaction Alert.",
                "Map Message Body to the Content of the Shortcut Input.",
            ]
        }
    }

    private var selectionNoun: String {
        switch kind {
        case .applePay:
            "cards"
        case .appNotifications:
            "apps"
        case .bankSMS:
            "keywords"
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
