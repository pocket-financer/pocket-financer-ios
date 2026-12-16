import SwiftUI
import UIKit

nonisolated struct DirectionBRGBA: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(redByte: Int, greenByte: Int, blueByte: Int, alpha: Double = 1.0) {
        self.red = Double(redByte) / 255.0
        self.green = Double(greenByte) / 255.0
        self.blue = Double(blueByte) / 255.0
        self.alpha = alpha
    }

    var uiColor: UIColor {
        UIColor(
            red: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}

nonisolated struct DirectionBAdaptiveColor: Equatable, Sendable {
    let light: DirectionBRGBA
    let dark: DirectionBRGBA

    var uiColor: UIColor {
        UIColor { traitCollection in
            traitCollection.userInterfaceStyle == .dark ? dark.uiColor : light.uiColor
        }
    }

    var color: Color {
        Color(uiColor: uiColor)
    }
}

enum DirectionBColor {
    nonisolated static let canvasSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xF4, greenByte: 0xF1, blueByte: 0xEA),
        dark: DirectionBRGBA(redByte: 0x12, greenByte: 0x13, blueByte: 0x15)
    )

    nonisolated static let surfaceSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xFA, greenByte: 0xF8, blueByte: 0xF4),
        dark: DirectionBRGBA(redByte: 0x1B, greenByte: 0x1C, blueByte: 0x1F)
    )

    nonisolated static let surfaceRecessedSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xEA, greenByte: 0xE5, blueByte: 0xDA),
        dark: DirectionBRGBA(redByte: 0x24, greenByte: 0x26, blueByte: 0x2B)
    )

    nonisolated static let inkPrimarySpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0x12, greenByte: 0x13, blueByte: 0x15),
        dark: DirectionBRGBA(redByte: 0xF4, greenByte: 0xF1, blueByte: 0xEA)
    )

    nonisolated static let inkMutedSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0x68, greenByte: 0x63, blueByte: 0x5B),
        dark: DirectionBRGBA(redByte: 0x9A, greenByte: 0x95, blueByte: 0x8B)
    )

    nonisolated static let ruleSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xDD, greenByte: 0xD7, blueByte: 0xCB),
        dark: DirectionBRGBA(redByte: 0x2B, greenByte: 0x2D, blueByte: 0x32)
    )

    nonisolated static let ruleStrongSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xC5, greenByte: 0xBE, blueByte: 0xB0),
        dark: DirectionBRGBA(redByte: 0x3E, greenByte: 0x41, blueByte: 0x48)
    )

    nonisolated static let vermilionSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xDF, greenByte: 0x49, blueByte: 0x26),
        dark: DirectionBRGBA(redByte: 0xE8, greenByte: 0x5B, blueByte: 0x3A)
    )

    nonisolated static let vermilionSoftSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xDF, greenByte: 0x49, blueByte: 0x26, alpha: 0.12),
        dark: DirectionBRGBA(redByte: 0xE8, greenByte: 0x5B, blueByte: 0x3A, alpha: 0.18)
    )

    nonisolated static let greenSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0x1A, greenByte: 0x7A, blueByte: 0x4C),
        dark: DirectionBRGBA(redByte: 0x2C, greenByte: 0xA5, blueByte: 0x6A)
    )

    nonisolated static let greenSoftSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0x1A, greenByte: 0x7A, blueByte: 0x4C, alpha: 0.12),
        dark: DirectionBRGBA(redByte: 0x2C, greenByte: 0xA5, blueByte: 0x6A, alpha: 0.18)
    )

    nonisolated static let amberSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xB4, greenByte: 0x69, blueByte: 0x1E),
        dark: DirectionBRGBA(redByte: 0xE0, greenByte: 0x9B, blueByte: 0x4B)
    )

    nonisolated static let amberSoftSpec = DirectionBAdaptiveColor(
        light: DirectionBRGBA(redByte: 0xB4, greenByte: 0x69, blueByte: 0x1E, alpha: 0.14),
        dark: DirectionBRGBA(redByte: 0xE0, greenByte: 0x9B, blueByte: 0x4B, alpha: 0.20)
    )

    nonisolated static let outflowScaleSpecs: [DirectionBAdaptiveColor] = [
        surfaceRecessedSpec,
        DirectionBAdaptiveColor(
            light: DirectionBRGBA(redByte: 0xF2, greenByte: 0xD2, blueByte: 0xC7),
            dark: DirectionBRGBA(redByte: 0x3E, greenByte: 0x24, blueByte: 0x1E)
        ),
        DirectionBAdaptiveColor(
            light: DirectionBRGBA(redByte: 0xEB, greenByte: 0xAA, blueByte: 0x95),
            dark: DirectionBRGBA(redByte: 0x6B, greenByte: 0x32, blueByte: 0x24)
        ),
        DirectionBAdaptiveColor(
            light: DirectionBRGBA(redByte: 0xE4, greenByte: 0x7A, blueByte: 0x5A),
            dark: DirectionBRGBA(redByte: 0xA8, greenByte: 0x44, blueByte: 0x2C)
        ),
        vermilionSpec,
    ]

    nonisolated static let inflowScaleSpecs: [DirectionBAdaptiveColor] = [
        surfaceRecessedSpec,
        DirectionBAdaptiveColor(
            light: DirectionBRGBA(redByte: 0xCF, greenByte: 0xE4, blueByte: 0xD7),
            dark: DirectionBRGBA(redByte: 0x1B, greenByte: 0x33, blueByte: 0x27)
        ),
        DirectionBAdaptiveColor(
            light: DirectionBRGBA(redByte: 0x9A, greenByte: 0xC8, blueByte: 0xAD),
            dark: DirectionBRGBA(redByte: 0x20, greenByte: 0x52, blueByte: 0x39)
        ),
        DirectionBAdaptiveColor(
            light: DirectionBRGBA(redByte: 0x57, greenByte: 0xA3, blueByte: 0x7B),
            dark: DirectionBRGBA(redByte: 0x25, greenByte: 0x7A, blueByte: 0x50)
        ),
        greenSpec,
    ]

    nonisolated static var canvas: Color { canvasSpec.color }
    nonisolated static var surface: Color { surfaceSpec.color }
    nonisolated static var surfaceRecessed: Color { surfaceRecessedSpec.color }
    nonisolated static var inkPrimary: Color { inkPrimarySpec.color }
    nonisolated static var inkMuted: Color { inkMutedSpec.color }
    nonisolated static var rule: Color { ruleSpec.color }
    nonisolated static var ruleStrong: Color { ruleStrongSpec.color }
    nonisolated static var vermilion: Color { vermilionSpec.color }
    nonisolated static var vermilionSoft: Color { vermilionSoftSpec.color }
    nonisolated static var green: Color { greenSpec.color }
    nonisolated static var greenSoft: Color { greenSoftSpec.color }
    nonisolated static var amber: Color { amberSpec.color }
    nonisolated static var amberSoft: Color { amberSoftSpec.color }

    nonisolated static func outflowLevelSpec(_ level: Int) -> DirectionBAdaptiveColor {
        outflowScaleSpecs[clampedHeatmapLevel(level)]
    }

    nonisolated static func inflowLevelSpec(_ level: Int) -> DirectionBAdaptiveColor {
        inflowScaleSpecs[clampedHeatmapLevel(level)]
    }

    nonisolated static func outflowLevel(_ level: Int) -> Color {
        outflowLevelSpec(level).color
    }

    nonisolated static func inflowLevel(_ level: Int) -> Color {
        inflowLevelSpec(level).color
    }

    nonisolated private static func clampedHeatmapLevel(_ level: Int) -> Int {
        min(max(level, 0), 4)
    }
}
