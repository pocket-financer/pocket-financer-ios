import Foundation
import SwiftUI
import UIKit
import XCTest

@testable import PocketFinancer

final class DirectionBThemeTests: XCTestCase {
    func testAppearanceSettingsDefaultsToAutoPersistsAndResets() throws {
        let suiteName = "DirectionBThemeTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .auto)
        XCTAssertNil(AppAppearanceMode.auto.preferredColorScheme)
        XCTAssertEqual(AppAppearanceMode.light.preferredColorScheme, .light)
        XCTAssertEqual(AppAppearanceMode.dark.preferredColorScheme, .dark)

        AppearanceSettings.setMode(.light, in: defaults)
        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .light)

        AppearanceSettings.setMode(.dark, in: defaults)
        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .dark)

        defaults.set("  LIGHT  ", forKey: AppearanceSettings.key)
        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .light)

        defaults.set("unexpected-value", forKey: AppearanceSettings.key)
        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .auto)

        AppearanceSettings.reset(in: defaults)
        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .auto)
    }

    func testDirectionBColorTokensResolveExactLightAndDarkValues() {
        let cases: [(DirectionBAdaptiveColor, (Int, Int, Int, Double), (Int, Int, Int, Double))] = [
            (DirectionBColor.canvasSpec, (0xF4, 0xF1, 0xEA, 1.0), (0x12, 0x13, 0x15, 1.0)),
            (DirectionBColor.surfaceSpec, (0xFA, 0xF8, 0xF4, 1.0), (0x1B, 0x1C, 0x1F, 1.0)),
            (DirectionBColor.surfaceRecessedSpec, (0xEA, 0xE5, 0xDA, 1.0), (0x24, 0x26, 0x2B, 1.0)),
            (DirectionBColor.inkPrimarySpec, (0x12, 0x13, 0x15, 1.0), (0xF4, 0xF1, 0xEA, 1.0)),
            (DirectionBColor.inkMutedSpec, (0x68, 0x63, 0x5B, 1.0), (0x9A, 0x95, 0x8B, 1.0)),
            (DirectionBColor.ruleSpec, (0xDD, 0xD7, 0xCB, 1.0), (0x2B, 0x2D, 0x32, 1.0)),
            (DirectionBColor.ruleStrongSpec, (0xC5, 0xBE, 0xB0, 1.0), (0x3E, 0x41, 0x48, 1.0)),
            (DirectionBColor.vermilionSpec, (0xDF, 0x49, 0x26, 1.0), (0xE8, 0x5B, 0x3A, 1.0)),
            (DirectionBColor.vermilionSoftSpec, (0xDF, 0x49, 0x26, 0.12), (0xE8, 0x5B, 0x3A, 0.18)),
            (DirectionBColor.greenSpec, (0x1A, 0x7A, 0x4C, 1.0), (0x2C, 0xA5, 0x6A, 1.0)),
            (DirectionBColor.greenSoftSpec, (0x1A, 0x7A, 0x4C, 0.12), (0x2C, 0xA5, 0x6A, 0.18)),
            (DirectionBColor.amberSpec, (0xB4, 0x69, 0x1E, 1.0), (0xE0, 0x9B, 0x4B, 1.0)),
            (DirectionBColor.amberSoftSpec, (0xB4, 0x69, 0x1E, 0.14), (0xE0, 0x9B, 0x4B, 0.20)),
        ]

        for (token, expectedLight, expectedDark) in cases {
            assertResolvedRGBA(token.uiColor, style: .light, expected: expectedLight)
            assertResolvedRGBA(token.uiColor, style: .dark, expected: expectedDark)
        }
    }

    func testDirectionBHeatmapScalesResolveAllFiveLevelsAndClampBounds() {
        let expectedOutflow: [(Int, (Int, Int, Int), (Int, Int, Int))] = [
            (0, (0xEA, 0xE5, 0xDA), (0x24, 0x26, 0x2B)),
            (1, (0xF2, 0xD2, 0xC7), (0x3E, 0x24, 0x1E)),
            (2, (0xEB, 0xAA, 0x95), (0x6B, 0x32, 0x24)),
            (3, (0xE4, 0x7A, 0x5A), (0xA8, 0x44, 0x2C)),
            (4, (0xDF, 0x49, 0x26), (0xE8, 0x5B, 0x3A)),
        ]
        for (level, lightRGB, darkRGB) in expectedOutflow {
            let spec = DirectionBColor.outflowLevelSpec(level)
            assertResolvedRGBA(spec.uiColor, style: .light, expected: (lightRGB.0, lightRGB.1, lightRGB.2, 1.0))
            assertResolvedRGBA(spec.uiColor, style: .dark, expected: (darkRGB.0, darkRGB.1, darkRGB.2, 1.0))
        }

        let expectedInflow: [(Int, (Int, Int, Int), (Int, Int, Int))] = [
            (0, (0xEA, 0xE5, 0xDA), (0x24, 0x26, 0x2B)),
            (1, (0xCF, 0xE4, 0xD7), (0x1B, 0x33, 0x27)),
            (2, (0x9A, 0xC8, 0xAD), (0x20, 0x52, 0x39)),
            (3, (0x57, 0xA3, 0x7B), (0x25, 0x7A, 0x50)),
            (4, (0x1A, 0x7A, 0x4C), (0x2C, 0xA5, 0x6A)),
        ]
        for (level, lightRGB, darkRGB) in expectedInflow {
            let spec = DirectionBColor.inflowLevelSpec(level)
            assertResolvedRGBA(spec.uiColor, style: .light, expected: (lightRGB.0, lightRGB.1, lightRGB.2, 1.0))
            assertResolvedRGBA(spec.uiColor, style: .dark, expected: (darkRGB.0, darkRGB.1, darkRGB.2, 1.0))
        }

        XCTAssertEqual(DirectionBColor.outflowLevelSpec(-3), DirectionBColor.outflowLevelSpec(0))
        XCTAssertEqual(DirectionBColor.outflowLevelSpec(9), DirectionBColor.outflowLevelSpec(4))
        XCTAssertEqual(DirectionBColor.inflowLevelSpec(-1), DirectionBColor.inflowLevelSpec(0))
        XCTAssertEqual(DirectionBColor.inflowLevelSpec(7), DirectionBColor.inflowLevelSpec(4))
    }

    func testDirectionBRadiiMatchSpecification() {
        XCTAssertEqual(DirectionBRadius.card, 16)
        XCTAssertEqual(DirectionBRadius.row, 12)
        XCTAssertEqual(DirectionBRadius.chip, 8)
        XCTAssertEqual(DirectionBRadius.heatmapCell, 3)
        XCTAssertEqual(DirectionBRadius.hairline, 1)
    }

    @MainActor
    func testRamsCounterbalanceShapesMatchNormalizedSvgGeometry() {
        let canvas = CGRect(x: 0, y: 0, width: 512, height: 512)
        let upper = UpperCounterbalanceArmShape().path(in: canvas)
        let lower = LowerCounterbalanceArmShape().path(in: canvas)

        XCTAssertFalse(upper.isEmpty)
        XCTAssertFalse(lower.isEmpty)
        XCTAssertTrue(canvas.contains(upper.boundingRect))
        XCTAssertTrue(canvas.contains(lower.boundingRect))

        XCTAssertTrue(upper.contains(CGPoint(x: 240, y: 150)))
        XCTAssertTrue(upper.contains(CGPoint(x: 350, y: 170)))
        XCTAssertTrue(upper.contains(CGPoint(x: 160, y: 160)))
        XCTAssertFalse(upper.contains(CGPoint(x: 120, y: 120)))
        XCTAssertFalse(upper.contains(CGPoint(x: 256, y: 220)))
        XCTAssertFalse(upper.contains(CGPoint(x: 256, y: 256)))

        XCTAssertTrue(lower.contains(CGPoint(x: 272, y: 360)))
        XCTAssertTrue(lower.contains(CGPoint(x: 160, y: 340)))
        XCTAssertTrue(lower.contains(CGPoint(x: 352, y: 352)))
        XCTAssertFalse(lower.contains(CGPoint(x: 392, y: 392)))
        XCTAssertFalse(lower.contains(CGPoint(x: 256, y: 292)))
        XCTAssertFalse(lower.contains(CGPoint(x: 256, y: 256)))
    }

    private func assertResolvedRGBA(
        _ uiColor: UIColor,
        style: UIUserInterfaceStyle,
        expected: (Int, Int, Int, Double),
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let resolved = uiColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha), file: file, line: line)

        XCTAssertEqual(Double(red), Double(expected.0) / 255.0, accuracy: 0.0005, file: file, line: line)
        XCTAssertEqual(Double(green), Double(expected.1) / 255.0, accuracy: 0.0005, file: file, line: line)
        XCTAssertEqual(Double(blue), Double(expected.2) / 255.0, accuracy: 0.0005, file: file, line: line)
        XCTAssertEqual(Double(alpha), expected.3, accuracy: 0.0005, file: file, line: line)
    }
}
