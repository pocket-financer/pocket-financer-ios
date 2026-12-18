import Foundation
import SwiftData
import SwiftUI

struct AutomationSetupView: View {
    let capabilities: ShortcutPlatformCapabilities

    @Query private var shortcutAlerts: [InboxAlert]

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

                if let shortcutsURL = URL(string: "shortcuts://") {
                    sectionCard("OPEN SHORTCUTS") {
                        Link(destination: shortcutsURL) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Apple Shortcuts")
                                        .font(DirectionBFont.bodyMedium)
                                        .foregroundStyle(DirectionBColor.inkPrimary)
                                    Text("Manage or edit your personal automations anytime")
                                        .font(DirectionBFont.caption)
                                        .foregroundStyle(DirectionBColor.inkMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text("Open ↗")
                                    .font(DirectionBFont.monoSmall)
                                    .foregroundStyle(DirectionBColor.vermilion)
                                    .directionBSingleLineReadout()
                            }
                            .padding(14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("automation-open-shortcuts-button")
                    }
                }
            }
            .padding(16)
        }
        .directionBCanvas()
        .navigationTitle("Automation Setup")
        .navigationBarTitleDisplayMode(.inline)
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
