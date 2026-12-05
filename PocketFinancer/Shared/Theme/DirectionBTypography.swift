import SwiftUI

enum DirectionBRadius {
    nonisolated static let card: CGFloat = 16
    nonisolated static let row: CGFloat = 12
    nonisolated static let chip: CGFloat = 8
    nonisolated static let heatmapCell: CGFloat = 3
    nonisolated static let hairline: CGFloat = 1
}

enum DirectionBFont {
    static var screenTitle: Font { .system(.title3, design: .default, weight: .semibold) }
    static var sectionTitle: Font { .system(.subheadline, design: .default, weight: .semibold) }
    static var cardTitle: Font { .system(.headline, design: .default, weight: .semibold) }
    static var body: Font { .system(.subheadline, design: .default, weight: .regular) }
    static var bodyMedium: Font { .system(.subheadline, design: .default, weight: .medium) }
    static var caption: Font { .system(.footnote, design: .default, weight: .regular) }

    static var heroFigure: Font { tabularMono(.largeTitle, weight: .semibold) }
    static var monoAmount: Font { tabularMono(.callout, weight: .semibold) }
    static var monoSmall: Font { tabularMono(.caption, weight: .medium) }
    static var monoEyebrow: Font { tabularMono(.caption2, weight: .medium) }
    static var monoTimestamp: Font { tabularMono(.caption2, weight: .medium) }
    static var monoToken: Font { tabularMono(.footnote, weight: .regular) }
    static var monoBadge: Font { tabularMono(.caption2, weight: .semibold) }

    static func tabularMono(
        _ style: Font.TextStyle,
        weight: Font.Weight = .regular
    ) -> Font {
        Font.system(style, design: .monospaced, weight: weight).monospacedDigit()
    }
}

struct DirectionBTabularMonoModifier: ViewModifier {
    let style: Font.TextStyle
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content
            .font(DirectionBFont.tabularMono(style, weight: weight))
            .monospacedDigit()
    }
}

struct DirectionBSingleLineReadoutModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

extension View {
    func directionBTabularMono(
        _ style: Font.TextStyle = .body,
        weight: Font.Weight = .regular
    ) -> some View {
        modifier(DirectionBTabularMonoModifier(style: style, weight: weight))
    }

    func directionBSingleLineReadout() -> some View {
        modifier(DirectionBSingleLineReadoutModifier())
    }
}
