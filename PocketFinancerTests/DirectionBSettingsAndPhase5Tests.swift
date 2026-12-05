import Foundation
import SwiftUI
import XCTest

@testable import PocketFinancer

@MainActor
final class DirectionBSettingsAndPhase5Tests: XCTestCase {
    func testAppearanceModeRoundTripPersistenceAndColorSchemeMapping() throws {
        let suiteName = "DirectionBPhase5Tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .auto)
        XCTAssertNil(AppAppearanceMode.auto.preferredColorScheme)
        XCTAssertEqual(AppAppearanceMode.light.preferredColorScheme, .light)
        XCTAssertEqual(AppAppearanceMode.dark.preferredColorScheme, .dark)

        for mode in AppAppearanceMode.allCases {
            AppearanceSettings.setMode(mode, in: defaults)
            XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), mode)
        }

        AppearanceSettings.reset(in: defaults)
        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .auto)
    }

    func testPrimaryCurrencyConfirmationAndStrictSpanSettingsRoundTrip() throws {
        let suiteName = "DirectionBPhase5CurrencyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initialCurrency = PrimaryCurrencySettings.snapshot(in: defaults)
        XCTAssertFalse(initialCurrency.isConfirmed)
        XCTAssertEqual(initialCurrency.currentCode, "INR")

        PrimaryCurrencySettings.confirm("usd", in: defaults)
        let confirmed = PrimaryCurrencySettings.snapshot(in: defaults)
        XCTAssertTrue(confirmed.isConfirmed)
        XCTAssertEqual(confirmed.confirmedCode, "USD")
        XCTAssertEqual(confirmed.enabledProfiles, ["core-en"])

        XCTAssertFalse(ExtractionValidationSettings.isStrictSpanCoordinatesEnabled(in: defaults))
        ExtractionValidationSettings.setStrictSpanCoordinates(true, in: defaults)
        XCTAssertTrue(ExtractionValidationSettings.isStrictSpanCoordinatesEnabled(in: defaults))
        ExtractionValidationSettings.reset(in: defaults)
        XCTAssertFalse(ExtractionValidationSettings.isStrictSpanCoordinatesEnabled(in: defaults))
    }

    func testStorageDiagnosticAggregatesLocalInboxCountsAccurately() {
        let counts = StorageDiagnostic.from(statuses: [
            .pending,
            .processing,
            .needsReview,
            .needsReview,
            .imported,
            .imported,
            .imported,
            .rejected,
            .duplicate,
        ])

        XCTAssertEqual(counts.pending, 2)
        XCTAssertEqual(counts.needsReview, 2)
        XCTAssertEqual(counts.imported, 3)
        XCTAssertEqual(counts.rejected, 1)
        XCTAssertEqual(counts.duplicates, 1)

        let message = SettingsView.retryStatusMessage(
            retried: 2,
            before: StorageDiagnostic(pending: 1, needsReview: 1, imported: 0, rejected: 0, duplicates: 0),
            after: StorageDiagnostic(pending: 0, needsReview: 0, imported: 1, rejected: 1, duplicates: 0)
        )
        XCTAssertTrue(message.contains("Retried 2 saved alerts locally."))
        XCTAssertTrue(message.contains("1 imported."))
        XCTAssertTrue(message.contains("1 cleared as non-transaction."))
    }
}
