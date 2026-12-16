import Foundation
import SwiftUI

nonisolated enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .auto: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

nonisolated enum AppearanceSettings {
    static let key = "appAppearanceMode"
    static let defaultMode: AppAppearanceMode = .auto

    static func mode(from rawValue: String?) -> AppAppearanceMode {
        guard let rawValue else { return defaultMode }
        let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return AppAppearanceMode(rawValue: normalized) ?? defaultMode
    }

    static func currentMode(in defaults: UserDefaults = .standard) -> AppAppearanceMode {
        mode(from: defaults.string(forKey: key))
    }

    static func setMode(_ mode: AppAppearanceMode, in defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: key)
    }

    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

@propertyWrapper
struct AppAppearanceState: DynamicProperty {
    @AppStorage(AppearanceSettings.key) private var storedRawValue = AppearanceSettings.defaultMode.rawValue

    var wrappedValue: AppAppearanceMode {
        AppearanceSettings.mode(from: storedRawValue)
    }

    var projectedValue: Binding<AppAppearanceMode> {
        Binding(
            get: { AppearanceSettings.mode(from: storedRawValue) },
            set: { storedRawValue = $0.rawValue }
        )
    }
}
