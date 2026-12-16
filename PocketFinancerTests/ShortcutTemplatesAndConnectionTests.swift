import Foundation
import SwiftData
import XCTest

@testable import PocketFinancer

@MainActor
final class ShortcutTemplatesAndConnectionTests: XCTestCase {
    private let ios26 = ShortcutPlatformCapabilities(osMajorVersion: 26)
    private let ios27 = ShortcutPlatformCapabilities(osMajorVersion: 27)
    private let sampleURL = URL(string: "https://www.icloud.com/shortcuts/abc123DEF456")

    // MARK: - URL validation

    func testValidatedURLAcceptsICloudShortcutLinks() {
        XCTAssertEqual(
            ShortcutTemplateLinks.validatedURL(from: "https://www.icloud.com/shortcuts/abc123")?.absoluteString,
            "https://www.icloud.com/shortcuts/abc123"
        )
        XCTAssertEqual(
            ShortcutTemplateLinks.validatedURL(from: "https://icloud.com/shortcuts/0a1b2c3d4e5f")?.absoluteString,
            "https://icloud.com/shortcuts/0a1b2c3d4e5f"
        )
        XCTAssertNotNil(ShortcutTemplateLinks.validatedURL(from: "https://WWW.iCloud.com/shortcuts/abc-123_x/"))
    }

    func testValidatedURLRejectsMalformedAndUntrustedLinks() {
        let rejected: [String?] = [
            nil,
            "",
            "   ",
            "http://www.icloud.com/shortcuts/abc123",
            "https://example.com/shortcuts/abc123",
            "https://www.icloud.com.evil.example/shortcuts/abc123",
            "https://evil.example/www.icloud.com/shortcuts/abc123",
            "https://www.icloud.com/shortcuts/",
            "https://www.icloud.com/shortcuts",
            "https://www.icloud.com/",
            "https://www.icloud.com/other/abc123",
            "https://www.icloud.com/shortcuts/abc123/extra",
            "https://www.icloud.com/shortcuts/<APPLE_PAY_ID>",
            "https://www.icloud.com/shortcuts/abc 123",
            " https://www.icloud.com/shortcuts/abc123",
            "https://www.icloud.com/shortcuts/abc123\n",
            "https://user@www.icloud.com/shortcuts/abc123",
            "https://www.icloud.com:8443/shortcuts/abc123",
            "https://www.icloud.com/shortcuts/abc123?x=1",
            "https://www.icloud.com/shortcuts/abc123#frag",
            "shortcuts://run-shortcut?name=abc",
            "not a url",
        ]
        for raw in rejected {
            XCTAssertNil(ShortcutTemplateLinks.validatedURL(from: raw), "Expected rejection for \(raw ?? "nil")")
        }
    }

    func testConfiguredProductionLinksAreValidWhenPresent() {
        let singleLinks: [(ShortcutTemplateKind, String?)] = [
            (.applePay, ShortcutTemplateLinks.applePayURLString),
            (.appNotifications, ShortcutTemplateLinks.appNotificationsURLString),
        ]
        for (kind, raw) in singleLinks {
            XCTAssertEqual(ShortcutTemplateLinks.urlString(for: kind), raw)
            if let raw {
                XCTAssertNotNil(
                    ShortcutTemplateLinks.validatedURL(from: raw),
                    "\(kind) link is not a valid iCloud URL"
                )
            }
        }

        XCTAssertEqual(ShortcutTemplateLinks.urlString(for: .bankSMS), ShortcutTemplateLinks.bankSMSINRURLString)
        for config in ShortcutTemplateLinks.bankSMSVariantConfigs {
            guard let raw = config.urlString else { continue }
            XCTAssertNotNil(
                ShortcutTemplateLinks.validatedURL(from: raw),
                "\(config.id) link is not a valid iCloud URL"
            )
        }

        XCTAssertEqual(ShortcutTemplateLinks.installOptions(for: .applePay).count, 1)
        XCTAssertEqual(ShortcutTemplateLinks.installOptions(for: .appNotifications).count, 1)
        XCTAssertEqual(
            ShortcutTemplateLinks.installOptions(for: .bankSMS).map(\.badgeLabel),
            ["INR", "Rs", "₹"]
        )
    }

    // MARK: - Platform capabilities and ordering

    func testIOS26CapabilitiesOrderingAndOneTapGate() {
        XCTAssertFalse(ios26.supportsNotificationTrigger)
        XCTAssertFalse(ios26.supportsShareableAutomations)
        XCTAssertEqual(
            ShortcutTemplate.ordered(for: ios26).map(\.kind),
            [.applePay, .bankSMS, .appNotifications]
        )
        for kind in ShortcutTemplateKind.allCases {
            let template = ShortcutTemplate(kind: kind, iCloudURL: sampleURL)
            XCTAssertFalse(template.canUseOneTapInstall(on: ios26))
        }
        XCTAssertTrue(ShortcutTemplate(kind: .applePay, iCloudURL: nil).isSupported(on: ios26))
        XCTAssertTrue(ShortcutTemplate(kind: .bankSMS, iCloudURL: nil).isSupported(on: ios26))
        XCTAssertFalse(ShortcutTemplate(kind: .appNotifications, iCloudURL: nil).isSupported(on: ios26))
    }

    func testIOS27CapabilitiesOrderingAndOneTapGate() {
        XCTAssertTrue(ios27.supportsNotificationTrigger)
        XCTAssertTrue(ios27.supportsShareableAutomations)
        XCTAssertEqual(
            ShortcutTemplate.ordered(for: ios27).map(\.kind),
            [.applePay, .appNotifications, .bankSMS]
        )
        for kind in ShortcutTemplateKind.allCases {
            XCTAssertTrue(ShortcutTemplate(kind: kind, iCloudURL: nil).isSupported(on: ios27))
            XCTAssertTrue(ShortcutTemplate(kind: kind, iCloudURL: sampleURL).canUseOneTapInstall(on: ios27))
            XCTAssertFalse(ShortcutTemplate(kind: kind, iCloudURL: nil).canUseOneTapInstall(on: ios27))
        }
        XCTAssertTrue(ShortcutPlatformCapabilities(osMajorVersion: 28).supportsNotificationTrigger)
    }

    func testTemplateCatalogMetadataIsCompleteAndStable() {
        XCTAssertEqual(ShortcutTemplateKind.allCases.map(\.id), ["apple-pay", "app-notifications", "bank-sms"])
        XCTAssertEqual(ShortcutTemplate(kind: .applePay).minimumIOSMajorVersion, 26)
        XCTAssertEqual(ShortcutTemplate(kind: .appNotifications).minimumIOSMajorVersion, 27)
        XCTAssertEqual(ShortcutTemplate(kind: .bankSMS).minimumIOSMajorVersion, 26)
        for kind in ShortcutTemplateKind.allCases {
            let template = ShortcutTemplate(kind: kind)
            XCTAssertEqual(template.id, kind.id)
            XCTAssertFalse(template.title.isEmpty)
            XCTAssertFalse(template.eyebrow.isEmpty)
            XCTAssertFalse(template.subtitle.isEmpty)
            XCTAssertFalse(template.symbolName.isEmpty)
            XCTAssertEqual(template.postImportChecklist.count, 3)
            XCTAssertGreaterThanOrEqual(template.manualSteps(for: ios26).count, 3)
            XCTAssertGreaterThanOrEqual(template.manualSteps(for: ios27).count, 3)
        }
    }

    func testManualStepsAndPostImportChecklistReflectIOS27VsIOS26UI() {
        for kind in ShortcutTemplateKind.allCases {
            let template = ShortcutTemplate(kind: kind)

            let checklist = template.postImportChecklist.joined(separator: "\n")
            XCTAssertTrue(checklist.contains("Automation"))
            XCTAssertTrue(checklist.contains("Notify"))
            XCTAssertTrue(checklist.contains("Show When Run"))
            XCTAssertFalse(checklist.contains("Run Immediately"))

            let ios27Steps = template.manualSteps(for: ios27).joined(separator: "\n")
            XCTAssertTrue(ios27Steps.contains("Automation"))
            XCTAssertTrue(ios27Steps.contains("Notify"))
            XCTAssertTrue(ios27Steps.contains("Show When Run"))
            XCTAssertFalse(ios27Steps.contains("Run Immediately"))
        }

        let applePay27 = ShortcutTemplate(kind: .applePay).manualSteps(for: ios27).joined(separator: "\n")
        XCTAssertTrue(applePay27.contains("Wallet"))
        XCTAssertFalse(applePay27.contains("choose Transaction"))
        XCTAssertFalse(applePay27.contains("New Automation"))

        let notifications27 = ShortcutTemplate(kind: .appNotifications).manualSteps(for: ios27).joined(separator: "\n")
        XCTAssertTrue(notifications27.contains("Notification"))

        let sms27 = ShortcutTemplate(kind: .bankSMS).manualSteps(for: ios27).joined(separator: "\n")
        XCTAssertTrue(sms27.contains("Message"))

        let applePay26 = ShortcutTemplate(kind: .applePay).manualSteps(for: ios26).joined(separator: "\n")
        XCTAssertTrue(applePay26.contains("choose Transaction"))
        XCTAssertTrue(applePay26.contains("Run Immediately"))
        XCTAssertTrue(applePay26.contains("Show When Run"))

        let sms26 = ShortcutTemplate(kind: .bankSMS).manualSteps(for: ios26).joined(separator: "\n")
        XCTAssertTrue(sms26.contains("Message"))
        XCTAssertTrue(sms26.contains("Run Immediately"))
        XCTAssertTrue(sms26.contains("Show When Run"))
    }

    func testOrderedTemplatesResolveConfiguredLinksThroughValidator() {
        for template in ShortcutTemplate.ordered(for: ios27) {
            let expectedOptions = ShortcutTemplateLinks.installOptions(for: template.kind)
            XCTAssertEqual(template.installOptions, expectedOptions)
            XCTAssertEqual(template.iCloudURL, expectedOptions.first?.url)
        }
    }

    func testMultiOptionTemplateEnablesOneTapInstallOnIOS27Only() {
        let options = [
            ShortcutInstallOption(id: "bank-sms-inr", badgeLabel: "INR", url: sampleURL!),
            ShortcutInstallOption(id: "bank-sms-rs", badgeLabel: "Rs", url: sampleURL!),
        ]
        let template = ShortcutTemplate(kind: .bankSMS, installOptions: options)
        XCTAssertFalse(template.canUseOneTapInstall(on: ios26))
        XCTAssertTrue(template.canUseOneTapInstall(on: ios27))
        XCTAssertEqual(template.installOptions.map(\.id), ["bank-sms-inr", "bank-sms-rs"])
    }

    // MARK: - Connection snapshot

    func testSnapshotStartsEmptyAndIgnoresManualOrigin() {
        let empty = ShortcutConnectionSnapshot(alerts: [])
        XCTAssertFalse(empty.isAnyChannelConnected)
        XCTAssertEqual(empty.connectedChannelCount, 0)
        XCTAssertEqual(empty, .empty)
        for kind in ShortcutTemplateKind.allCases {
            XCTAssertFalse(empty.status(for: kind).isConnected)
            XCTAssertNil(empty.status(for: kind).lastReceivedAt)
        }

        let manualAlerts = [
            makeAlert(origin: .manual, channel: .manual),
            makeAlert(origin: .manual, channel: .sms),
            makeAlert(origin: .manual, channel: .appNotification),
            makeAlert(origin: .manual, channel: .walletTap),
        ]
        let snapshot = ShortcutConnectionSnapshot(alerts: manualAlerts)
        XCTAssertFalse(snapshot.isAnyChannelConnected)
        XCTAssertEqual(snapshot.connectedChannelCount, 0)
    }

    func testSnapshotMapsSourceChannelsToTemplateKinds() {
        let snapshot = ShortcutConnectionSnapshot(alerts: [
            makeAlert(origin: .shortcut, channel: .walletTap),
            makeAlert(origin: .shortcut, channel: .appNotification),
            makeAlert(origin: .shortcut, channel: .emailNotification),
            makeAlert(origin: .shortcut, channel: .sms),
            makeAlert(origin: .shortcut, channel: .manual),
        ])
        XCTAssertEqual(snapshot.status(for: .applePay).alertCount, 1)
        XCTAssertEqual(snapshot.status(for: .appNotifications).alertCount, 2)
        XCTAssertEqual(snapshot.status(for: .bankSMS).alertCount, 1)
        XCTAssertEqual(snapshot.connectedChannelCount, 3)
        XCTAssertEqual(snapshot.connectedKinds, [.applePay, .appNotifications, .bankSMS])
        XCTAssertTrue(snapshot.isAnyChannelConnected)
    }

    func testSnapshotConnectsSingleChannelOnly() {
        let snapshot = ShortcutConnectionSnapshot(alerts: [makeAlert(origin: .shortcut, channel: .sms)])
        XCTAssertTrue(snapshot.status(for: .bankSMS).isConnected)
        XCTAssertFalse(snapshot.status(for: .applePay).isConnected)
        XCTAssertFalse(snapshot.status(for: .appNotifications).isConnected)
        XCTAssertEqual(snapshot.connectedChannelCount, 1)
    }

    func testSnapshotTracksLatestDateAndCountAcrossAlerts() {
        let base = TestFixtures.receivedAt
        let snapshot = ShortcutConnectionSnapshot(alerts: [
            makeAlert(origin: .shortcut, channel: .appNotification, createdAt: base.addingTimeInterval(60)),
            makeAlert(origin: .shortcut, channel: .appNotification, createdAt: base.addingTimeInterval(600)),
            makeAlert(origin: .shortcut, channel: .appNotification, createdAt: base.addingTimeInterval(5)),
            makeAlert(origin: .manual, channel: .appNotification, createdAt: base.addingTimeInterval(9_000)),
            makeAlert(origin: .shortcut, channel: .walletTap, createdAt: base),
        ])
        let notifications = snapshot.status(for: .appNotifications)
        XCTAssertEqual(notifications.alertCount, 3)
        XCTAssertEqual(notifications.lastReceivedAt, base.addingTimeInterval(600))
        XCTAssertEqual(snapshot.status(for: .applePay).alertCount, 1)
        XCTAssertEqual(snapshot.status(for: .applePay).lastReceivedAt, base)
    }

    func testSnapshotStaysConnectedForTombstonedShortcutAlert() {
        let tombstone = makeAlert(origin: .shortcut, channel: .appNotification, createdAt: TestFixtures.receivedAt)
        tombstone.eraseSensitiveEvidence(now: tombstone.createdAt)
        tombstone.status = .rejected
        tombstone.rejectionCode = "tombstoned_excluded"
        XCTAssertTrue(tombstone.rawBody.isEmpty)
        XCTAssertNil(tombstone.sourceApplication)

        let snapshot = ShortcutConnectionSnapshot(alerts: [tombstone])
        XCTAssertTrue(snapshot.status(for: .appNotifications).isConnected)
        XCTAssertEqual(snapshot.status(for: .appNotifications).lastReceivedAt, TestFixtures.receivedAt)
        XCTAssertTrue(snapshot.isAnyChannelConnected)
    }

    func testSyntheticTestNotificationTombstoneConnectsAppNotificationsEndToEnd() async throws {
        let (defaults, cleanup) = makeManualModeDefaults()
        defer { cleanup() }
        let database = try TestFixtures.makeInMemoryDatabase()

        let receipt = try await ImportTransactionAlertIntent.execute(
            body: "Your OTP for login is 123456. Do not share with anyone.",
            title: "Test",
            subtitle: "Shortcut check",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Shortcuts Test App",
            defaults: defaults,
            openDatabase: { database }
        )
        XCTAssertEqual(receipt.disposition, .rejected)

        let alerts = try ModelContext(database.container).fetch(FetchDescriptor<InboxAlert>())
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts.allSatisfy { $0.rawBody.isEmpty })
        let snapshot = ShortcutConnectionSnapshot(alerts: alerts)
        XCTAssertTrue(snapshot.status(for: .appNotifications).isConnected)
    }

    // MARK: - Backend subtitle ingestion

    func testIntentSubtitleProducesCanonicalFourLineBodyAndAppNotificationChannel() async throws {
        let (defaults, cleanup) = makeManualModeDefaults()
        defer { cleanup() }
        let database = try TestFixtures.makeInMemoryDatabase()

        let receipt = try await ImportTransactionAlertIntent.execute(
            body: "$5.75 · Visa ••1234",
            title: "Starbucks",
            subtitle: "Chase Sapphire",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Google Wallet",
            defaults: defaults,
            openDatabase: { database }
        )
        XCTAssertEqual(receipt.disposition, .queued)

        let alert = try XCTUnwrap(ModelContext(database.container).fetch(FetchDescriptor<InboxAlert>()).first)
        XCTAssertEqual(alert.sourceChannel, .appNotification)
        XCTAssertEqual(alert.originRawValue, AlertOrigin.shortcut.rawValue)
        XCTAssertEqual(alert.rawBody, "[Google Wallet]\nStarbucks\nChase Sapphire\n$5.75 · Visa ••1234")
    }

    func testIntentOmitsSubtitleThatDuplicatesTitleOrBody() async throws {
        let (defaults, cleanup) = makeManualModeDefaults()
        defer { cleanup() }
        let database = try TestFixtures.makeInMemoryDatabase()

        _ = try await ImportTransactionAlertIntent.execute(
            body: "$5.75 · Visa ••1234",
            title: "Starbucks",
            subtitle: "Starbucks",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Google Wallet",
            defaults: defaults,
            openDatabase: { database }
        )
        _ = try await ImportTransactionAlertIntent.execute(
            body: "$6.75 · Visa ••1234",
            title: "Starbucks",
            subtitle: "$6.75 · Visa ••1234",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Google Wallet",
            defaults: defaults,
            openDatabase: { database }
        )

        let bodies = try ModelContext(database.container).fetch(FetchDescriptor<InboxAlert>()).map(\.rawBody)
        XCTAssertEqual(
            Set(bodies),
            [
                "[Google Wallet]\nStarbucks\n$5.75 · Visa ••1234",
                "[Google Wallet]\nStarbucks\n$6.75 · Visa ••1234",
            ]
        )
    }

    func testIntentResolvesAppNotificationWhenOnlySubtitleIsPresent() async throws {
        let (defaults, cleanup) = makeManualModeDefaults()
        defer { cleanup() }
        let database = try TestFixtures.makeInMemoryDatabase()

        let receipt = try await ImportTransactionAlertIntent.execute(
            body: "Rs.250.00 debited at Demo Store",
            title: nil,
            subtitle: "HDFC Bank",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: nil,
            defaults: defaults,
            openDatabase: { database }
        )
        XCTAssertEqual(receipt.disposition, .queued)

        let alert = try XCTUnwrap(ModelContext(database.container).fetch(FetchDescriptor<InboxAlert>()).first)
        XCTAssertEqual(alert.sourceChannel, .appNotification)
        XCTAssertEqual(alert.rawBody, "HDFC Bank\nRs.250.00 debited at Demo Store")
    }

    func testIntentWithoutSubtitleRemainsBackwardCompatible() async throws {
        let (defaults, cleanup) = makeManualModeDefaults()
        defer { cleanup() }
        let database = try TestFixtures.makeInMemoryDatabase()

        let receipt = try await ImportTransactionAlertIntent.execute(
            body: TestFixtures.validBody,
            sender: "SYNTH-SUB",
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Messages",
            defaults: defaults,
            openDatabase: { database }
        )
        XCTAssertEqual(receipt.disposition, .queued)

        let alert = try XCTUnwrap(ModelContext(database.container).fetch(FetchDescriptor<InboxAlert>()).first)
        XCTAssertEqual(alert.sourceChannel, .sms)
        XCTAssertEqual(alert.rawBody, TestFixtures.validBody)

        let initialized = ImportTransactionAlertIntent(body: "x", title: "t", subtitle: "s")
        XCTAssertEqual(initialized.subtitle, "s")
        XCTAssertNil(ImportTransactionAlertIntent(body: "x").subtitle)
    }

    func testSelfNotificationGuardStillRejectsWhenSubtitleIsPresent() async throws {
        let (defaults, cleanup) = makeManualModeDefaults()
        defer { cleanup() }
        let database = try TestFixtures.makeInMemoryDatabase()

        var sources = ["Pocket Financer", "PocketFinancer"]
        if let bundleID = Bundle.main.bundleIdentifier {
            sources.append(bundleID)
        }
        for source in sources {
            let receipt = try await ImportTransactionAlertIntent.execute(
                body: "1 alert saved locally.",
                title: "Transaction saved",
                subtitle: "Rs.500.00 debited",
                sender: nil,
                receivedAt: TestFixtures.receivedAt,
                sourceApplication: source,
                defaults: defaults,
                openDatabase: { database }
            )
            XCTAssertEqual(receipt.disposition, .ignoredSelf)
        }
        XCTAssertTrue(try ModelContext(database.container).fetch(FetchDescriptor<InboxAlert>()).isEmpty)
    }

    func testAlertSourceIdentitySubtitleChannelAndCanonicalBody() {
        XCTAssertEqual(
            AlertSourceIdentity.resolveSourceChannel(sourceApplication: nil, title: nil, subtitle: "HDFC Bank"),
            .appNotification
        )
        XCTAssertEqual(
            AlertSourceIdentity.resolveSourceChannel(sourceApplication: nil, title: nil, subtitle: "   "),
            .sms
        )
        XCTAssertEqual(AlertSourceIdentity.resolveSourceChannel(sourceApplication: "Messages", title: nil), .sms)
        XCTAssertEqual(
            AlertSourceIdentity.resolveSourceChannel(
                sourceApplication: nil,
                title: nil,
                subtitle: "HDFC Bank",
                explicitChannel: .walletTap
            ),
            .walletTap
        )

        XCTAssertEqual(
            AlertSourceIdentity.canonicalAlertBody(
                body: "Body",
                title: "Title",
                subtitle: "Subtitle",
                sourceApplication: "Bank App",
                channel: .appNotification
            ),
            "[Bank App]\nTitle\nSubtitle\nBody"
        )
        XCTAssertEqual(
            AlertSourceIdentity.canonicalAlertBody(
                body: "Body",
                title: nil,
                subtitle: "  Subtitle  ",
                sourceApplication: nil,
                channel: .appNotification
            ),
            "Subtitle\nBody"
        )
        XCTAssertEqual(
            AlertSourceIdentity.canonicalAlertBody(
                body: "[Bank App]\nTitle\nBody",
                title: "Title",
                subtitle: "Subtitle",
                sourceApplication: "Bank App",
                channel: .appNotification
            ),
            "[Bank App]\nTitle\nBody"
        )
        XCTAssertEqual(
            AlertSourceIdentity.canonicalAlertBody(
                body: "Body",
                title: "Title",
                subtitle: "Subtitle",
                sourceApplication: "Messages",
                channel: .sms
            ),
            "Body"
        )
    }

    func testIngestionServiceDeduplicatesReplayWithSubtitle() async throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = ModelContext(database.container)
        let service = AlertIngestionService(context: context)

        let first = try service.enqueue(
            body: "$5.75 · Visa ••1234",
            title: "Starbucks",
            subtitle: "Chase Sapphire",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Google Wallet",
            origin: .shortcut
        )
        let replay = try service.enqueue(
            body: "$5.75 · Visa ••1234",
            title: "Starbucks",
            subtitle: "Chase Sapphire",
            sender: nil,
            receivedAt: TestFixtures.receivedAt,
            sourceApplication: "Google Wallet",
            origin: .shortcut
        )
        XCTAssertEqual(first.disposition, .queued)
        XCTAssertEqual(replay.alertID, first.alertID)
        XCTAssertEqual(try context.fetch(FetchDescriptor<InboxAlert>()).count, 1)
    }

    // MARK: - Helpers

    private func makeAlert(
        origin: AlertOrigin,
        channel: AlertSourceChannel,
        createdAt: Date = TestFixtures.receivedAt
    ) -> InboxAlert {
        InboxAlert(
            sourceIdentity: "synthetic-\(UUID().uuidString)",
            contentDigest: CanonicalJSON.sha256(UUID().uuidString),
            origin: origin,
            sourceApplication: "Synthetic App",
            sourceChannel: channel,
            sender: "SYNTH",
            rawBody: TestFixtures.validBody,
            receivedAt: createdAt,
            now: createdAt
        )
    }

    private func makeManualModeDefaults() -> (UserDefaults, () -> Void) {
        let suiteName = "PocketFinancerTests.ShortcutTemplates.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        AlertProcessingSettings.setMode(.manual, in: defaults)
        PrimaryCurrencySettings.confirm("USD", in: defaults)
        return (defaults, { defaults.removePersistentDomain(forName: suiteName) })
    }
}
