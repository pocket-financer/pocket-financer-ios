import SwiftUI

struct DirectionBCanvasModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(DirectionBColor.inkPrimary)
            .background(DirectionBColor.canvas.ignoresSafeArea())
    }
}

struct DirectionBCardModifier: ViewModifier {
    let padding: CGFloat
    let cornerRadius: CGFloat
    let background: Color
    let borderColor: Color
    let lineWidth: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(background, in: shape)
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: lineWidth)
            )
    }
}

struct DirectionBRecessedModifier: ViewModifier {
    let cornerRadius: CGFloat
    let borderColor: Color?
    let lineWidth: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .background(DirectionBColor.surfaceRecessed, in: shape)
            .overlay {
                if let borderColor {
                    shape.strokeBorder(borderColor, lineWidth: lineWidth)
                }
            }
    }
}

struct DirectionBHairlineRule: View {
    enum Axis {
        case horizontal
        case vertical
    }

    let axis: Axis
    let color: Color
    let thickness: CGFloat

    init(
        axis: Axis = .horizontal,
        color: Color = DirectionBColor.rule,
        thickness: CGFloat = DirectionBRadius.hairline
    ) {
        self.axis = axis
        self.color = color
        self.thickness = thickness
    }

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(
                width: axis == .vertical ? thickness : nil,
                height: axis == .horizontal ? thickness : nil
            )
            .accessibilityHidden(true)
    }
}

extension View {
    func directionBCanvas() -> some View {
        modifier(DirectionBCanvasModifier())
    }

    func directionBCard(
        padding: CGFloat = 16,
        cornerRadius: CGFloat = DirectionBRadius.card,
        background: Color = DirectionBColor.surface,
        borderColor: Color = DirectionBColor.rule,
        lineWidth: CGFloat = DirectionBRadius.hairline
    ) -> some View {
        modifier(
            DirectionBCardModifier(
                padding: padding,
                cornerRadius: cornerRadius,
                background: background,
                borderColor: borderColor,
                lineWidth: lineWidth
            )
        )
    }

    func directionBRecessed(
        cornerRadius: CGFloat = DirectionBRadius.row,
        borderColor: Color? = DirectionBColor.rule,
        lineWidth: CGFloat = DirectionBRadius.hairline
    ) -> some View {
        modifier(
            DirectionBRecessedModifier(
                cornerRadius: cornerRadius,
                borderColor: borderColor,
                lineWidth: lineWidth
            )
        )
    }
}
