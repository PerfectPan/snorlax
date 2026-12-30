import Foundation

/// User-selectable color appearance for Snorlax content windows.
public enum AppAppearance: String, CaseIterable, Codable, Equatable, Sendable {
    case light
    case dark
    case auto

    public var title: String {
        switch self {
        case .light: return "Light"
        case .dark: return "Dark"
        case .auto: return "Auto"
        }
    }
}

public protocol AppearanceStore {
    func load() -> AppAppearance
    func save(_ appearance: AppAppearance)
}

public final class UserDefaultsAppearanceStore: AppearanceStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "io.github.perfectpan.snorlax.appearance") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> AppAppearance {
        guard let raw = defaults.string(forKey: key),
              let value = AppAppearance(rawValue: raw) else {
            return .auto
        }
        return value
    }

    public func save(_ appearance: AppAppearance) {
        defaults.set(appearance.rawValue, forKey: key)
    }
}

public final class InMemoryAppearanceStore: AppearanceStore {
    private var current: AppAppearance

    public init(initial: AppAppearance = .auto) {
        self.current = initial
    }

    public func load() -> AppAppearance {
        current
    }

    public func save(_ appearance: AppAppearance) {
        current = appearance
    }
}
