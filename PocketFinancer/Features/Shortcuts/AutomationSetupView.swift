import AppIntents
import Foundation
import SwiftData
import SwiftUI
import UIKit

struct AutomationSetupView: View {
    let capabilities: ShortcutPlatformCapabilities

    @Query private var shortcutAlerts: [InboxAlert]
    @State private var copiedSample = false
    @State private var copyResetTask: Task<Void, Never>?

    init(capabilities: ShortcutPlatformCapabilities = .current) {
        self.capabilities = capabilities
        let shortcutOrigin = AlertOrigin.shortcut.rawValue
        _shortcutAlerts = Query(
            filter: #Predicate<InboxAlert> { $0.originRawValue == shortcutOrigin }
        )
    }

    private var snapshot: ShortcutConnectionSnapshot {
        ShortcutConnectionSnapshot(alerts: shortcutAlerts)
    }

    private var orderedTemplates: [ShortcutTemplate] {
        ShortcutTemplate.ordered(for: capabilities)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ShortcutConnectionStatusBanner(capabilities: capabilities, isCompact: false)

                ForEach(Array(orderedTemplates.enumerated()), id: \.element.id) { index, template in
                    ShortcutTemplateCard(
                        template: template,
                        capabilities: capabilities,
                        connectionStatus: snapshot.status(for: template.kind),
                        stepIndex: index + 1
                    )
                }

                sectionCard("OPEN SHORTCUTS") {
                    VStack(alignment: .leading, spacing: 10) {
                        ShortcutsLink()
                            .shortcutsLinkStyle(.automaticOutline)

                        if let shortcutsURL = URL(string: "shortcuts://") {
                            Link(destination: shortcutsURL) {
                                Label("Launch Shortcuts ↗", systemImage: "arrow.up.forward.app")
                                    .font(DirectionBFont.monoSmall)
                                    .foregroundStyle(DirectionBColor.vermilion)
                            }
                        }
                    }
                    .padding(14)
                }

                sectionCard("SYNTHETIC TEST ALERT") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(ManualAlertImportView.sample)
                            .font(DirectionBFont.monoToken)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                            .textSelection(.enabled)

                        Button {
                            copySampleAlert()
                        } label: {
                            Label(
                                copiedSample ? "Copied" : "Copy Sample",
                                systemImage: copiedSample ? "checkmark" : "doc.on.doc"
                            )
                            .font(DirectionBFont.monoSmall)
                            .foregroundStyle(
                                copiedSample ? DirectionBColor.green : DirectionBColor.inkPrimary
                            )
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                copiedSample ? DirectionBColor.greenSoft : DirectionBColor.surfaceRecessed,
                                in: RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: DirectionBRadius.chip, style: .continuous)
                                    .strokeBorder(
                                        copiedSample ? DirectionBColor.green.opacity(0.35) : DirectionBColor.rule,
                                        lineWidth: DirectionBRadius.hairline
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("automation-copy-sample-button")

                        Text(
                            "Paste this synthetic alert into a test message or use + → Paste Alert on "
                                + "Transactions to verify an automation end-to-end. "
                                + "Never place a real account alert in screenshots, issues, or source control."
                        )
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                }
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("Automation Setup")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }

    private func copySampleAlert() {
        UIPasteboard.general.string = ManualAlertImportView.sample
        copiedSample = true
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copiedSample = false
        }
    }

    private func sectionCard<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
    }
}
