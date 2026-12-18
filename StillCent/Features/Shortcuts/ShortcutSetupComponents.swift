import Foundation
import SwiftData
import SwiftUI

extension ShortcutTemplateTint {
    var color: Color {
        switch self {
        case .vermilion:
            DirectionBColor.vermilion
        case .green:
            DirectionBColor.green
        case .amber:
            DirectionBColor.amber
        }
    }

    var softColor: Color {
        switch self {
        case .vermilion:
            DirectionBColor.vermilionSoft
        case .green:
            DirectionBColor.greenSoft
        case .amber:
            DirectionBColor.amberSoft
        }
    }
}

struct ShortcutConnectionStatusBanner: View {
    let capabilities: ShortcutPlatformCapabilities
    let isCompact: Bool

    @Query private var shortcutAlerts: [InboxAlert]

    init(
        capabilities: ShortcutPlatformCapabilities = .current,
        isCompact: Bool = false
    ) {
        self.capabilities = capabilities
        self.isCompact = isCompact
        let shortcutOrigin = AlertOrigin.shortcut.rawValue
        _shortcutAlerts = Query(
            filter: #Predicate<InboxAlert> { $0.originRawValue == shortcutOrigin }
        )
    }

    private var snapshot: ShortcutConnectionSnapshot {
        ShortcutConnectionSnapshot(alerts: shortcutAlerts)
    }

    private var visibleKinds: [ShortcutTemplateKind] {
        ShortcutTemplate.orderedKinds(for: capabilities).filter { kind in
            ShortcutTemplate(kind: kind).isSupported(on: capabilities)
        }
    }

    private var activeVisibleChannelCount: Int {
        var count = 0
        for kind in visibleKinds where snapshot.status(for: kind).isConnected {
            count += 1
        }
        return count
    }

    private var statusHeadline: String {
        if snapshot.isAnyChannelConnected {
            let active = max(activeVisibleChannelCount, snapshot.connectedChannelCount)
            return "Connected · \(active) of \(visibleKinds.count) active"
        }
        return "Waiting for first alert…"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 10 : 12) {
            HStack(spacing: 10) {
                statusDot

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusHeadline)
                        .font(isCompact ? DirectionBFont.monoSmall : DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !isCompact && !snapshot.isAnyChannelConnected {
                        Text("Updates automatically as soon as Apple Shortcuts sends your first alert.")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(snapshot.isAnyChannelConnected ? "LIVE" : "READY")
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(
                        snapshot.isAnyChannelConnected ? DirectionBColor.green : DirectionBColor.amber
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        snapshot.isAnyChannelConnected ? DirectionBColor.greenSoft : DirectionBColor.amberSoft,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )
                    .directionBSingleLineReadout()
            }

            HStack(spacing: 6) {
                ForEach(visibleKinds) { kind in
                    channelStatusPill(for: kind, status: snapshot.status(for: kind))
                }
            }
        }
        .directionBCard(padding: isCompact ? 12 : 14, cornerRadius: DirectionBRadius.card)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("automation-connection-banner")
    }

    private var statusDot: some View {
        ZStack {
            Circle()
                .fill(snapshot.isAnyChannelConnected ? DirectionBColor.greenSoft : DirectionBColor.amberSoft)
                .frame(width: 16, height: 16)
            Circle()
                .fill(snapshot.isAnyChannelConnected ? DirectionBColor.green : DirectionBColor.amber)
                .frame(width: 8, height: 8)
        }
        .accessibilityHidden(true)
    }

    private func channelStatusPill(
        for kind: ShortcutTemplateKind,
        status: ShortcutChannelConnectionStatus
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: status.isConnected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(status.isConnected ? DirectionBColor.green : DirectionBColor.inkMuted)

                Text(shortLabel(for: kind))
                    .font(DirectionBFont.monoBadge)
                    .foregroundStyle(
                        status.isConnected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted
                    )
                    .lineLimit(1)
            }

            if !isCompact, status.isConnected, let lastReceivedAt = status.lastReceivedAt {
                Text(lastReceivedAt, style: .relative)
                    .font(DirectionBFont.monoTimestamp)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            status.isConnected ? DirectionBColor.greenSoft : DirectionBColor.surfaceRecessed,
            in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                .strokeBorder(
                    status.isConnected ? DirectionBColor.green.opacity(0.35) : DirectionBColor.rule,
                    lineWidth: DirectionBRadius.hairline
                )
        )
    }

    private func shortLabel(for kind: ShortcutTemplateKind) -> String {
        switch kind {
        case .applePay:
            "Apple Pay"
        case .appNotifications:
            "Notifications"
        case .bankSMS:
            "Bank SMS"
        }
    }
}

struct ShortcutTemplateCard: View {
    let template: ShortcutTemplate
    let capabilities: ShortcutPlatformCapabilities
    let connectionStatus: ShortcutChannelConnectionStatus
    let stepIndex: Int?

    @Environment(\.openURL) private var openURL
    @State private var manualStepsExpanded = false

    init(
        template: ShortcutTemplate,
        capabilities: ShortcutPlatformCapabilities = .current,
        connectionStatus: ShortcutChannelConnectionStatus? = nil,
        stepIndex: Int? = nil
    ) {
        self.template = template
        self.capabilities = capabilities
        self.connectionStatus = connectionStatus ?? .empty(template.kind)
        self.stepIndex = stepIndex
    }

    private var eyebrowText: String {
        if let stepIndex {
            return "\(stepIndex) · \(template.eyebrow)"
        }
        return template.eyebrow
    }

    private var isSupported: Bool {
        template.isSupported(on: capabilities)
    }

    private var consumerSubtitle: String {
        switch template.kind {
        case .applePay:
            "Logs automatically whenever you tap Apple Pay on iPhone or Apple Watch."
        case .appNotifications:
            "Captures banking, UPI, and wallet notifications from the apps you choose."
        case .bankSMS:
            "Optional backup for bank text messages — duplicates merge automatically."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrowText)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 12) {
                headerRow

                DirectionBHairlineRule()

                if !isSupported {
                    unsupportedIOS26Content
                } else if template.canUseOneTapInstall(on: capabilities) {
                    oneTapInstallContent(options: template.installOptions)
                } else {
                    manualSetupContent
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .directionBCard(padding: 14, cornerRadius: DirectionBRadius.card)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shortcut-template-card-\(template.id)")
    }

    private var headerRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: template.symbolName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isSupported ? template.tint.color : DirectionBColor.amber)
                .frame(width: 32, height: 32)
                .background(
                    isSupported ? template.tint.softColor : DirectionBColor.amberSoft,
                    in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(template.title)
                        .font(DirectionBFont.cardTitle)
                        .foregroundStyle(DirectionBColor.inkPrimary)

                    Spacer(minLength: 4)

                    if connectionStatus.isConnected {
                        Text("CONNECTED")
                            .font(DirectionBFont.monoBadge)
                            .foregroundStyle(DirectionBColor.green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                DirectionBColor.greenSoft,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                            .directionBSingleLineReadout()
                    } else if !isSupported {
                        Text("REQUIRES iOS 27+")
                            .font(DirectionBFont.monoBadge)
                            .foregroundStyle(DirectionBColor.amber)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                DirectionBColor.amberSoft,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                            .directionBSingleLineReadout()
                            .accessibilityIdentifier("shortcut-ios27-badge")
                    }
                }

                Text(consumerSubtitle)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var unsupportedIOS26Content: some View {
        Text(
            "Notification automations require iOS 27 or later. "
                + "Update to capture banking, UPI, and wallet notifications automatically — "
                + "Apple Pay and Bank SMS work right now on iOS 26."
        )
        .font(DirectionBFont.caption)
        .foregroundStyle(DirectionBColor.inkMuted)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func oneTapInstallContent(options: [ShortcutInstallOption]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if options.count == 1, let option = options.first {
                oneTapInstallButton(
                    title: option.badgeLabel.map { "Add \($0)" } ?? "Add to Shortcuts",
                    option: option
                )
            } else {
                HStack(spacing: 8) {
                    ForEach(options) { option in
                        oneTapInstallButton(
                            title: option.badgeLabel.map { "Add \($0)" } ?? "Add",
                            option: option
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("AFTER ADDING")
                    .font(DirectionBFont.monoEyebrow)
                    .foregroundStyle(DirectionBColor.inkMuted)

                ForEach(Array(template.postImportChecklist.enumerated()), id: \.offset) { index, step in
                    AutomationStep(number: index + 1, text: step)
                }
            }

            if let channelNote {
                Text(channelNote)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            DirectionBHairlineRule()

            DisclosureGroup("Manual setup steps", isExpanded: $manualStepsExpanded) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(
                        Array(template.manualSteps(for: capabilities).enumerated()),
                        id: \.offset
                    ) { index, step in
                        AutomationStep(number: index + 1, text: step)
                    }
                }
                .padding(.top, 10)
            }
            .font(DirectionBFont.caption.weight(.medium))
            .tint(DirectionBColor.inkMuted)
        }
    }

    private func oneTapInstallButton(title: String, option: ShortcutInstallOption) -> some View {
        Button {
            openURL(option.url)
        } label: {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
            }
            .font(DirectionBFont.monoSmall)
            .foregroundStyle(DirectionBColor.canvas)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                DirectionBColor.inkPrimary,
                in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shortcut-install-button-\(option.id)")
    }

    private var manualSetupContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if capabilities.supportsShareableAutomations {
                Text("Follow these steps in Apple Shortcuts to connect this channel.")
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(
                Array(template.manualSteps(for: capabilities).enumerated()),
                id: \.offset
            ) { index, step in
                AutomationStep(number: index + 1, text: step)
            }

            if let channelNote {
                Text(channelNote)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }

            Button {
                if let shortcutsURL = URL(string: "shortcuts://") {
                    openURL(shortcutsURL)
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Open Shortcuts")
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .font(DirectionBFont.monoSmall)
                .foregroundStyle(DirectionBColor.vermilion)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    DirectionBColor.vermilionSoft,
                    in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            .accessibilityIdentifier("shortcut-install-button-\(template.id)")
        }
    }

    private var channelNote: String? {
        switch template.kind {
        case .applePay:
            nil
        case .appNotifications:
            "Leave StillCent unchecked in the Notification trigger to avoid loops."
        case .bankSMS:
            "If both a Wallet or App alert and a Bank SMS arrive for the same payment, "
                + "StillCent merges them automatically."
        }
    }
}

struct AutomationStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(DirectionBFont.monoBadge)
                .foregroundStyle(DirectionBColor.canvas)
                .frame(width: 24, height: 24)
                .background(DirectionBColor.inkPrimary, in: Circle())
            Text(text)
                .font(DirectionBFont.body)
                .foregroundStyle(DirectionBColor.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
