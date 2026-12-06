import Foundation
import SwiftUI

private enum RamsCounterbalanceGeometry {
    nonisolated static let viewBoxSize = 512.0
    nonisolated static let center = 256.0
    nonisolated static let outerRadius = 132.0
    nonisolated static let innerRadius = 66.0
    nonisolated static let armGapHalf = 16.0
    nonisolated static let centerDotRadius = 39.0
    nonisolated static let innerTheta = asin(armGapHalf / innerRadius)
    nonisolated static let innerDeltaX = sqrt(innerRadius * innerRadius - armGapHalf * armGapHalf)

    nonisolated static func transform(in rect: CGRect) -> (scale: Double, originX: Double, originY: Double) {
        let scale = min(Double(rect.width), Double(rect.height)) / viewBoxSize
        let originX = Double(rect.midX) - center * scale
        let originY = Double(rect.midY) - center * scale
        return (scale, originX, originY)
    }

    nonisolated static func point(
        _ x: Double,
        _ y: Double,
        scale: Double,
        originX: Double,
        originY: Double
    ) -> CGPoint {
        CGPoint(x: originX + x * scale, y: originY + y * scale)
    }
}

struct UpperCounterbalanceArmShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        let (scale, originX, originY) = RamsCounterbalanceGeometry.transform(in: rect)
        func pt(_ x: Double, _ y: Double) -> CGPoint {
            RamsCounterbalanceGeometry.point(x, y, scale: scale, originX: originX, originY: originY)
        }

        let outerRadius = CGFloat(RamsCounterbalanceGeometry.outerRadius * scale)
        let innerRadius = CGFloat(RamsCounterbalanceGeometry.innerRadius * scale)
        let innerTheta = RamsCounterbalanceGeometry.innerTheta
        let innerEndX = RamsCounterbalanceGeometry.center + RamsCounterbalanceGeometry.innerDeltaX

        var path = Path()
        path.move(to: pt(108, 240))
        path.addArc(
            center: pt(240, 240),
            radius: outerRadius,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.addLine(to: pt(404, 108))
        path.addLine(to: pt(404, 240))
        path.addLine(to: pt(innerEndX, 240))
        path.addArc(
            center: pt(256, 256),
            radius: innerRadius,
            startAngle: .radians(-innerTheta),
            endAngle: .radians(-.pi + innerTheta),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

struct LowerCounterbalanceArmShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        let (scale, originX, originY) = RamsCounterbalanceGeometry.transform(in: rect)
        func pt(_ x: Double, _ y: Double) -> CGPoint {
            RamsCounterbalanceGeometry.point(x, y, scale: scale, originX: originX, originY: originY)
        }

        let outerRadius = CGFloat(RamsCounterbalanceGeometry.outerRadius * scale)
        let innerRadius = CGFloat(RamsCounterbalanceGeometry.innerRadius * scale)
        let innerTheta = RamsCounterbalanceGeometry.innerTheta
        let innerStartX = RamsCounterbalanceGeometry.center - RamsCounterbalanceGeometry.innerDeltaX

        var path = Path()
        path.move(to: pt(404, 272))
        path.addArc(
            center: pt(272, 272),
            radius: outerRadius,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: pt(108, 404))
        path.addLine(to: pt(108, 272))
        path.addLine(to: pt(innerStartX, 272))
        path.addArc(
            center: pt(256, 256),
            radius: innerRadius,
            startAngle: .radians(.pi - innerTheta),
            endAngle: .radians(innerTheta),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

struct RamsCounterbalanceMark: View {
    let size: CGFloat
    let cornerRadius: CGFloat?
    let showsBackground: Bool
    let backgroundColor: Color
    let inkColor: Color
    let accentColor: Color

    init(
        size: CGFloat = 24,
        cornerRadius: CGFloat? = nil,
        showsBackground: Bool = true,
        backgroundColor: Color = DirectionBColor.canvas,
        inkColor: Color = DirectionBColor.inkPrimary,
        accentColor: Color = DirectionBColor.vermilion
    ) {
        self.size = size
        self.cornerRadius = cornerRadius
        self.showsBackground = showsBackground
        self.backgroundColor = backgroundColor
        self.inkColor = inkColor
        self.accentColor = accentColor
    }

    private var resolvedCornerRadius: CGFloat {
        cornerRadius ?? (size * 0.25)
    }

    private var centerDotDiameter: CGFloat {
        size * CGFloat((RamsCounterbalanceGeometry.centerDotRadius * 2.0) / RamsCounterbalanceGeometry.viewBoxSize)
    }

    var body: some View {
        ZStack {
            if showsBackground {
                RoundedRectangle(cornerRadius: resolvedCornerRadius, style: .continuous)
                    .fill(backgroundColor)
            }

            UpperCounterbalanceArmShape()
                .fill(inkColor)

            LowerCounterbalanceArmShape()
                .fill(inkColor)

            Circle()
                .fill(accentColor)
                .frame(width: centerDotDiameter, height: centerDotDiameter)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
