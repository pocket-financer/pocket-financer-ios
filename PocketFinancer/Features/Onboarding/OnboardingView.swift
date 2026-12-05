import AppIntents
import SwiftUI

struct OnboardingView: View {
    let onComplete: () -> Void

    @State private var page = 0
    @State private var primaryCurrency = PrimaryCurrencySettings.currentCode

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
                    subtitle:
                        "iOS requires you to create the Message automation. "
                        + "Pocket Financer cannot install or read it silently.",
                    tint: DirectionBColor.vermilion
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        AutomationStep(number: 1, text: "Open Shortcuts and create a personal Message automation.")
                        AutomationStep(
                            number: 2,
                            text:
                                "Use a Message Contains text filter for your bank alerts (such as debited or Rs). "
                                + "Do not add a Sender condition."
                        )
                        AutomationStep(
                            number: 3,
                            text:
                                "Add Import Transaction Alert. Set Message Body to the incoming message’s "
                                + "Content property once; do not add a second Shortcut Input variable."
                        )
                        AutomationStep(number: 4, text: "Choose automatic execution when iOS offers it.")

                        ShortcutsLink()
                            .shortcutsLinkStyle(.automaticOutline)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)

                        Text("You can finish setup later. Manual alert import always remains available.")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.inkMuted)
                    }
                    .directionBCard(padding: 16, cornerRadius: DirectionBRadius.card)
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
