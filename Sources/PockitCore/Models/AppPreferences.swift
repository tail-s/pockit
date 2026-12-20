import Foundation

public enum DrawerEdge: String, CaseIterable, Sendable, Codable, Identifiable {
    case right
    case left

    public var id: String { rawValue }
}

public enum PostDragBehavior: String, CaseIterable, Sendable, Codable, Identifiable {
    case keepItems
    case hideDrawer
    case clearItems

    public var id: String { rawValue }
}

public enum ShakeSensitivity: String, CaseIterable, Sendable, Codable, Identifiable {
    case low
    case medium
    case high

    public var id: String { rawValue }

    public var requiredReversals: Int {
        switch self {
        case .low: return 4
        case .medium: return 3
        case .high: return 2
        }
    }

    public var minimumSegmentDistance: Double {
        switch self {
        case .low: return 48
        case .medium: return 34
        case .high: return 24
        }
    }

    public var timeWindowSeconds: TimeInterval {
        switch self {
        case .low: return 0.42
        case .medium: return 0.48
        case .high: return 0.55
        }
    }
}

public enum AppLanguage: String, CaseIterable, Sendable, Codable, Identifiable {
    case system
    case korean
    case english
    case japanese

    public var id: String { rawValue }
}

public struct HotKeyShortcut: Sendable, Equatable, Codable {
    /// Carbon virtual key code (default 35 = kVK_ANSI_P).
    public var keyCode: UInt32
    /// Carbon modifier flags (controlKey = 4096, optionKey = 2048, shiftKey = 512, cmdKey = 256).
    public var carbonModifiers: UInt32
    public var keyLabel: String

    public init(keyCode: UInt32, carbonModifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.keyLabel = keyLabel
    }

    /// Default ⌃⌥P (Control + Option + P)
    public static let defaultToggle = HotKeyShortcut(
        keyCode: 35,
        carbonModifiers: 4096 | 2048,
        keyLabel: "P"
    )

    public var displayString: String {
        var result = ""
        if (carbonModifiers & 4096) != 0 { result += "⌃" }
        if (carbonModifiers & 2048) != 0 { result += "⌥" }
        if (carbonModifiers & 512) != 0 { result += "⇧" }
        if (carbonModifiers & 256) != 0 { result += "⌘" }
        result += keyLabel.uppercased()
        return result
    }
}

public struct AppPreferences: Sendable, Equatable, Codable {
    public var drawerEdge: DrawerEdge
    public var edgeAutoOpenEnabled: Bool
    public var edgeHoverDelayMs: Int
    public var shakeToSummonEnabled: Bool
    public var shakeSensitivity: ShakeSensitivity
    public var postDragBehavior: PostDragBehavior
    public var buddyMotionEnabled: Bool
    public var idleBlinkEnabled: Bool
    public var launchAtLogin: Bool
    public var language: AppLanguage
    public var hotKey: HotKeyShortcut?
    public var hasCompletedFirstLaunch: Bool
    public var showMenuBarCount: Bool
    public var persistShelfAcrossLaunches: Bool
    public var autoCollectScreenshots: Bool
    public var downloadDraggedWebImageURLs: Bool

    public init(
        drawerEdge: DrawerEdge = .right,
        edgeAutoOpenEnabled: Bool = true,
        edgeHoverDelayMs: Int = 180,
        shakeToSummonEnabled: Bool = true,
        shakeSensitivity: ShakeSensitivity = .medium,
        postDragBehavior: PostDragBehavior = .keepItems,
        buddyMotionEnabled: Bool = true,
        idleBlinkEnabled: Bool = true,
        launchAtLogin: Bool = false,
        language: AppLanguage = .system,
        hotKey: HotKeyShortcut? = .defaultToggle,
        hasCompletedFirstLaunch: Bool = false,
        showMenuBarCount: Bool = false,
        persistShelfAcrossLaunches: Bool = false,
        autoCollectScreenshots: Bool = false,
        downloadDraggedWebImageURLs: Bool = true
    ) {
        self.drawerEdge = drawerEdge
        self.edgeAutoOpenEnabled = edgeAutoOpenEnabled
        self.edgeHoverDelayMs = min(max(edgeHoverDelayMs, 100), 350)
        self.shakeToSummonEnabled = shakeToSummonEnabled
        self.shakeSensitivity = shakeSensitivity
        self.postDragBehavior = postDragBehavior
        self.buddyMotionEnabled = buddyMotionEnabled
        self.idleBlinkEnabled = idleBlinkEnabled
        self.launchAtLogin = launchAtLogin
        self.language = language
        self.hotKey = hotKey
        self.hasCompletedFirstLaunch = hasCompletedFirstLaunch
        self.showMenuBarCount = showMenuBarCount
        self.persistShelfAcrossLaunches = persistShelfAcrossLaunches
        self.autoCollectScreenshots = autoCollectScreenshots
        self.downloadDraggedWebImageURLs = downloadDraggedWebImageURLs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        drawerEdge = try c.decodeIfPresent(DrawerEdge.self, forKey: .drawerEdge) ?? .right
        edgeAutoOpenEnabled = try c.decodeIfPresent(Bool.self, forKey: .edgeAutoOpenEnabled) ?? true
        edgeHoverDelayMs = min(max(try c.decodeIfPresent(Int.self, forKey: .edgeHoverDelayMs) ?? 180, 100), 350)
        shakeToSummonEnabled = try c.decodeIfPresent(Bool.self, forKey: .shakeToSummonEnabled) ?? true
        shakeSensitivity = try c.decodeIfPresent(ShakeSensitivity.self, forKey: .shakeSensitivity) ?? .medium
        postDragBehavior = try c.decodeIfPresent(PostDragBehavior.self, forKey: .postDragBehavior) ?? .keepItems
        buddyMotionEnabled = try c.decodeIfPresent(Bool.self, forKey: .buddyMotionEnabled) ?? true
        idleBlinkEnabled = try c.decodeIfPresent(Bool.self, forKey: .idleBlinkEnabled) ?? true
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        hotKey = try c.decodeIfPresent(HotKeyShortcut.self, forKey: .hotKey)
        hasCompletedFirstLaunch = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedFirstLaunch) ?? false
        showMenuBarCount = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarCount) ?? false
        persistShelfAcrossLaunches = try c.decodeIfPresent(Bool.self, forKey: .persistShelfAcrossLaunches) ?? false
        autoCollectScreenshots = try c.decodeIfPresent(Bool.self, forKey: .autoCollectScreenshots) ?? false
        downloadDraggedWebImageURLs = try c.decodeIfPresent(Bool.self, forKey: .downloadDraggedWebImageURLs) ?? true
    }
}

@MainActor
public final class PreferencesStore {
    private let defaults: UserDefaults
    private let key = "com.pockit.preferences.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> AppPreferences {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return decoded
    }

    public func save(_ preferences: AppPreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: key)
    }
}
