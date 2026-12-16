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
            return "Install pre-wired Shortcuts for Apple Pay, banking/UPI notifications, or Bank SMS."
        }
        return "Capture Apple Pay taps or Bank SMS via Shortcuts automations. App notifications unlock on iOS 27+."
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                OnboardingPage(
                    showsBrandMark: true,
                    symbol: "lock.shield.fill",
                    title: "Your finances stay yours",
                    subtitle: "Alerts, transactions, and AI processing remain on this iPhone.",
                    tint: DirectionBColor.green
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        PrivacyPoint(symbol: "iphone", text: "No account login or bank connection")
                        DirectionBHairlineRule()
                        PrivacyPoint(symbol: "icloud.slash", text: "No CloudKit or transaction backup")
                        DirectionBHairlineRule()
                        PrivacyPoint(symbol: "network.slash", text: "No remote model, tracking, or analytics")
                    }
                    .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
                }
                .tag(0)

                OnboardingPage(
                    showsBrandMark: false,
                    symbol: "apple.intelligence",
                    title: "Understand alerts locally",
                    subtitle:
                        "Apple's on-device model extracts a draft; Pocket Financer verifies evidence before saving.",
                    tint: DirectionBColor.inkPrimary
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
                        "This is a fallback only when an alert does not name a currency. "
                        + "Explicit source evidence always wins.",
                    tint: DirectionBColor.amber
                ) {
                    Picker("Primary currency", selection: $primaryCurrency) {
                        ForEach(PrimaryCurrencySettings.supportedCodes, id: \.self) { code in
                            Text(code).tag(code)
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
                    title: "Connect with Shortcuts",
                    subtitle: shortcutsSubtitle,
                    tint: DirectionBColor.vermilion
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        ShortcutConnectionStatusBanner(capabilities: capabilities, isCompact: true)

                        VStack(alignment: .leading, spacing: 14) {
                            if hasConfiguredOneTapTemplates {
                                onboardingOneTapTemplatesContent
                            } else {
                                onboardingManualSetupContent
                            }

                            Text(
                                "You can finish setup later in Settings → Automation Setup. "
                                    + "Manual + entry is always ready."
                            )
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
                    }
                }
                .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            Button {
                if page < 3 {
                    withAnimation { page += 1 }
                } else {
                    PrimaryCurrencySettings.confirm(primaryCurrency)
                    onComplete()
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
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
            .accessibilityIdentifier(page < 3 ? "onboarding-continue" : "onboarding-finish")
        }
        .directionBCanvas()
    }

    private var onboardingOneTapTemplatesContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(orderedTemplates.enumerated()), id: \.element.id) { index, template in
                if index > 0 {
                    DirectionBHairlineRule()
                }
                onboardingTemplateRow(for: template)
            }

            Text(
                "After adding, toggle Automation ON, pick your cards, apps, or keyword, "
                    + "and keep Notify and Show When Run OFF."
            )
            .font(DirectionBFont.caption)
            .foregroundStyle(DirectionBColor.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func onboardingTemplateRow(for template: ShortcutTemplate) -> some View {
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
                    Text(template.title)
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text(template.subtitle)
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if canOneTap, options.count == 1, let option = options.first {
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
                        Text("Setup ↗")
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

            if canOneTap, options.count > 1 {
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

    private var onboardingManualSetupContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if capabilities.supportsNotificationTrigger {
                AutomationStep(
                    number: 1,
                    text:
                        "Apple Pay (Instant): New Shortcut → Automation → Wallet "
                        + "(\"When I tap a Wallet Card or Pass\") → Import Wallet Transaction "
                        + "(expand (⌄) for Amount, Merchant, Card or Pass)."
                )
                AutomationStep(
                    number: 2,
                    text:
                        "App Notifications: New Shortcut → Automation → Notification for your bank, wallet, "
                        + "or UPI apps → Import Transaction Alert (expand (⌄) for Body, Title, Subtitle, App Name)."
                )
                AutomationStep(
                    number: 3,
                    text:
                        "Optional Bank SMS: New Shortcut → Automation → Message (Contains Rs / INR / ₹ / debited) → "
                        + "Import Transaction Alert (Shortcut Input → Content)."
                )
                AutomationStep(
                    number: 4,
                    text:
                        "Keep Automation ON and Notify OFF on the trigger card, "
                        + "and toggle Show When Run OFF on the Pocket Financer action."
                )
            } else {
                AutomationStep(
                    number: 1,
                    text:
                        "Apple Pay (Instant): Shortcuts → Automation tab → New Automation → Transaction → "
                        + "Import Wallet Transaction (Amount, Counterparty / Merchant, Card or Pass)."
                )
                AutomationStep(
                    number: 2,
                    text:
                        "Optional Bank SMS: Shortcuts → Automation tab → New Automation → Message "
                        + "(Contains Rs / INR / ₹ / debited) → Import Transaction Alert (Shortcut Input → Content)."
                )
                AutomationStep(
                    number: 3,
                    text:
                        "Choose Run Immediately when iOS offers it, "
                        + "and toggle Show When Run OFF on the Pocket Financer action."
                )

                HStack(alignment: .top, spacing: 8) {
                    Text("iOS 27+")
                        .font(DirectionBFont.monoBadge)
                        .foregroundStyle(DirectionBColor.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            DirectionBColor.amberSoft,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                        )
                        .directionBSingleLineReadout()
                        .accessibilityIdentifier("shortcut-ios27-badge")

                    Text(
                        "App Notifications (Google Pay, PhonePe, Revolut, Monzo, Chase) "
                            + "require iOS 27+. Apple Pay and Bank SMS work now on iOS 26."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .directionBRecessed(cornerRadius: DirectionBRadius.row)
            }

            ShortcutsLink()
                .shortcutsLinkStyle(.automaticOutline)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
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
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(DirectionBFont.bodyMedium)
            .foregroundStyle(DirectionBColor.inkPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
