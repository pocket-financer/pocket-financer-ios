import AppIntents
import Foundation
import SwiftUI

struct OnboardingView: View {
    let onComplete: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var page = 0
    @State private var primaryCurrency = PrimaryCurrencySettings.currentCode

    private var capabilities: ShortcutPlatformCapabilities {
        ShortcutPlatformCapabilities.current
    }

    private var orderedTemplates: [ShortcutTemplate] {
        ShortcutTemplate.ordered(for: capabilities)
    }

    private var hasConfiguredOneTapTemplates: Bool {
        orderedTemplates.contains { $0.canUseOneTapInstall(on: capabilities) }
    }

    private var shortcutsSubtitle: String {
        if capabilities.supportsNotificationTrigger {
            return "Connect Apple Shortcuts once so Apple Pay, payment notifications, and bank SMS log themselves."
        }
        return "Connect Apple Shortcuts once so Apple Pay taps and bank SMS log themselves. "
            + "App notifications unlock on iOS 27+."
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                OnboardingPage(
                    showsBrandMark: true,
                    symbol: "lock.shield.fill",
                    title: "Your finances stay yours",
                    subtitle:
                        "Pay as you normally do. StillCent turns your payment alerts into a clean ledger — "
                        + "right on this iPhone.",
                    tint: DirectionBColor.green
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        PrivacyPoint(
                            symbol: "bolt.fill",
                            tint: DirectionBColor.vermilion,
                            title: "Automatic from your alerts",
                            detail: "Captures Apple Pay, payment notifications & bank SMS after quick setup"
                        )
                        DirectionBHairlineRule()
                        PrivacyPoint(
                            symbol: "iphone",
                            tint: DirectionBColor.inkPrimary,
                            title: "No bank login or account linking",
                            detail: "Your credentials never touch StillCent"
                        )
                        DirectionBHairlineRule()
                        PrivacyPoint(
                            symbol: "lock.fill",
                            tint: DirectionBColor.green,
                            title: "Completely on-device",
                            detail: "No external servers, tracking, or analytics"
                        )
                    }
                    .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
                }
                .tag(0)

                OnboardingPage(
                    showsBrandMark: false,
                    symbol: "apple.intelligence",
                    title: "Smart, completely on-device",
                    subtitle:
                        "Apple Intelligence reads your payment alerts right on this iPhone — nothing ever leaves your device.",
                    tint: DirectionBColor.green
                ) {
                    CurrentModelStatusView()
                        .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
                }
                .tag(1)

                OnboardingPage(
                    showsBrandMark: false,
                    symbol: CurrencyFormatter.symbolName(for: primaryCurrency, filled: true),
                    title: "Choose your primary currency",
                    subtitle:
                        "Your default currency when an alert doesn't specify one. "
                        + "Other currencies are detected automatically.",
                    tint: DirectionBColor.amber
                ) {
                    Picker("Primary currency", selection: $primaryCurrency) {
                        ForEach(PrimaryCurrencySettings.supportedCodes, id: \.self) { code in
                            Text(currencyDisplayLabel(for: code)).tag(code)
                        }
                    }
                    .pickerStyle(.wheel)
                    .directionBCard(padding: 8, cornerRadius: DirectionBRadius.card)
                    .accessibilityIdentifier("primary-currency-picker")
                }
                .tag(2)

                OnboardingPage(
                    showsBrandMark: false,
                    symbol: "command",
                    title: "Turn on automatic capture",
                    subtitle: shortcutsSubtitle,
                    tint: DirectionBColor.vermilion
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(orderedTemplates.enumerated()), id: \.element.id) { index, template in
                                if index > 0 {
                                    DirectionBHairlineRule()
                                }
                                onboardingTemplateRow(for: template)
                            }
                        }
                        .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)

                        if !hasConfiguredOneTapTemplates {
                            ShortcutsLink()
                                .shortcutsLinkStyle(.automaticOutline)
                                .frame(maxWidth: .infinity)
                        }

                        Text("You can finish or adjust this anytime in Settings → Automations.")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            VStack(spacing: 8) {
                Button {
                    if page < 3 {
                        withAnimation { page += 1 }
                    } else {
                        completeOnboarding()
                    }
                } label: {
                    Text(page < 3 ? "Continue" : "Start Tracking")
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.canvas)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            DirectionBColor.inkPrimary,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(page < 3 ? "onboarding-continue" : "onboarding-finish")

                if page == 3 {
                    Button {
                        completeOnboarding()
                    } label: {
                        Text("Skip for now")
                            .font(DirectionBFont.caption.weight(.medium))
                            .foregroundStyle(DirectionBColor.inkMuted)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("onboarding-skip")
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .directionBCanvas()
    }

    private func completeOnboarding() {
        PrimaryCurrencySettings.confirm(primaryCurrency)
        onComplete()
    }

    private func currencySymbol(for code: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        formatter.locale = Locale(identifier: code == "INR" ? "en_IN" : Locale.current.identifier)
        return formatter.currencySymbol ?? code
    }

    private func currencyDisplayLabel(for code: String) -> String {
        let symbol = currencySymbol(for: code)
        let prefix = symbol == code ? code : "\(symbol) \(code)"
        if let name = Locale.current.localizedString(forCurrencyCode: code), !name.isEmpty {
            return "\(prefix) — \(name)"
        }
        return prefix
    }

    private func onboardingChannelTitle(for template: ShortcutTemplate) -> String {
        switch template.kind {
        case .applePay:
            "Apple Pay"
        case .appNotifications:
            "Bank & UPI Notifications"
        case .bankSMS:
            "Bank SMS"
        }
    }

    private func onboardingChannelSubtitle(for template: ShortcutTemplate) -> String {
        switch template.kind {
        case .applePay:
            "Instant capture on every tap"
        case .appNotifications:
            "Banking, UPI & wallet apps you choose"
        case .bankSMS:
            "Optional backup for card & bank alerts"
        }
    }

    private func onboardingTemplateRow(for template: ShortcutTemplate) -> some View {
        let isSupported = template.isSupported(on: capabilities)
        let canOneTap = template.canUseOneTapInstall(on: capabilities)
        let options = template.installOptions

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: template.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(template.tint.color)
                    .frame(width: 28, height: 28)
                    .background(
                        template.tint.softColor,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(onboardingChannelTitle(for: template))
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text(onboardingChannelSubtitle(for: template))
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !isSupported {
                    Text("iOS \(template.minimumIOSMajorVersion)+")
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(DirectionBColor.amber)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            DirectionBColor.amberSoft,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                        )
                        .directionBSingleLineReadout()
                        .accessibilityIdentifier("shortcut-ios27-badge")
                } else if canOneTap, options.count == 1, let option = options.first {
                    onboardingInstallPill(
                        title: option.badgeLabel.map { "Add \($0) ↗" } ?? "Add ↗",
                        accessibilityID: "shortcut-install-button-\(option.id)",
                        url: option.url
                    )
                } else if !canOneTap {
                    Button {
                        if let shortcutsURL = URL(string: "shortcuts://") {
                            openURL(shortcutsURL)
                        }
                    } label: {
                        Text("Set Up ↗")
                            .font(DirectionBFont.monoBadge)
                            .foregroundStyle(DirectionBColor.vermilion)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                DirectionBColor.vermilionSoft,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .directionBSingleLineReadout()
                    .accessibilityIdentifier("shortcut-install-button-\(template.id)")
                }
            }

            if isSupported, canOneTap, options.count > 1 {
                HStack(spacing: 8) {
                    ForEach(options) { option in
                        onboardingInstallPill(
                            title: option.badgeLabel.map { "Add \($0) ↗" } ?? "Add ↗",
                            accessibilityID: "shortcut-install-button-\(option.id)",
                            url: option.url
                        )
                    }
                }
                .padding(.leading, 38)
            }
        }
    }

    private func onboardingInstallPill(title: String, accessibilityID: String, url: URL) -> some View {
        Button {
            openURL(url)
        } label: {
            Text(title)
                .font(DirectionBFont.monoBadge)
                .foregroundStyle(DirectionBColor.canvas)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    DirectionBColor.inkPrimary,
                    in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .directionBSingleLineReadout()
        .accessibilityIdentifier(accessibilityID)
    }
}

private struct OnboardingPage<Content: View>: View {
    let showsBrandMark: Bool
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 28)

                if showsBrandMark {
                    RamsCounterbalanceMark(size: 56, showsBackground: false)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 84, height: 84)
                        .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
                }

                VStack(spacing: 8) {
                    Text(title)
                        .font(.title.bold())
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .multilineTextAlignment(.center)
                    Text(subtitle)
                        .font(DirectionBFont.body)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .multilineTextAlignment(.center)
                }

                content
                    .frame(maxWidth: 560)

                Spacer(minLength: 48)
            }
            .padding(.horizontal, 24)
        }
    }
}

private struct PrivacyPoint: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(
                    DirectionBColor.surfaceRecessed,
                    in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DirectionBFont.bodyMedium)
                    .foregroundStyle(DirectionBColor.inkPrimary)
                Text(detail)
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
