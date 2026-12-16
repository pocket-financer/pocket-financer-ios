import Foundation

enum ExtractionValidationSettings {
    nonisolated static let strictSpanCoordinatesKey = "strictSpanCoordinatesEnabled"
    nonisolated static let defaultStrictSpanCoordinates = false

    nonisolated static func isStrictSpanCoordinatesEnabled(
        in defaults: UserDefaults = .standard
    ) -> Bool {
        guard defaults.object(forKey: strictSpanCoordinatesKey) != nil else {
            return defaultStrictSpanCoordinates
        }
        return defaults.bool(forKey: strictSpanCoordinatesKey)
    }

    nonisolated static func setStrictSpanCoordinates(
        _ enabled: Bool,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: strictSpanCoordinatesKey)
    }

    nonisolated static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: strictSpanCoordinatesKey)
    }
}
