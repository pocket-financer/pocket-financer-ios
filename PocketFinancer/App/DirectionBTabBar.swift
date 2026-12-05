import SwiftUI

enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case home
    case transactions
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home:
            "Home"
        case .transactions:
            "Transactions"
        case .settings:
            "Settings"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .home:
            "tab-home"
        case .transactions:
            "tab-transactions"
        case .settings:
            "tab-settings"
        }
    }

    func systemImage(isSelected: Bool) -> String {
        switch self {
        case .home:
            isSelected ? "square.grid.2x2.fill" : "square.grid.2x2"
        case .transactions:
            isSelected ? "list.bullet.rectangle.portrait.fill" : "list.bullet.rectangle.portrait"
        case .settings:
            isSelected ? "gearshape.fill" : "gearshape"
        }
    }
}

struct DirectionBTabBar: View {
    @Binding var selectedTab: AppTab
    let reviewCount: Int

    private static let badgeInk = Color(red: 0xFA / 255.0, green: 0xF8 / 255.0, blue: 0xF4 / 255.0)

    var body: some View {
        VStack(spacing: 0) {
            DirectionBHairlineRule()

            HStack(spacing: 0) {
                ForEach(AppTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    let badgeCount = tab == .transactions ? reviewCount : 0

                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.systemImage(isSelected: isSelected))
                                .font(.system(size: 19, weight: isSelected ? .semibold : .regular))
                                .frame(height: 22)
                                .overlay(alignment: .topTrailing) {
                                    if badgeCount > 0 {
                                        Text(badgeCount > 99 ? "99+" : "\(badgeCount)")
                                            .font(DirectionBFont.monoBadge)
                                            .foregroundStyle(Self.badgeInk)
                                            .padding(.horizontal, 4)
                                            .frame(minWidth: 16, minHeight: 16)
                                            .background(DirectionBColor.vermilion, in: Capsule())
                                            .offset(x: 11, y: -5)
                                    }
                                }

                            Text(tab.title)
                                .font(.caption2.weight(isSelected ? .semibold : .medium))
                                .lineLimit(1)

                            Circle()
                                .fill(isSelected ? DirectionBColor.vermilion : Color.clear)
                                .frame(width: 4, height: 4)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(isSelected ? DirectionBColor.inkPrimary : DirectionBColor.inkMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityValue(badgeCount > 0 ? "\(badgeCount) need review" : "")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier(tab.accessibilityIdentifier)
                }
            }
            .padding(.horizontal, 8)
        }
        .background(DirectionBColor.surface.ignoresSafeArea(edges: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("main-tab-bar")
    }
}
