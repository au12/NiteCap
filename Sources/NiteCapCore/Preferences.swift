import Foundation

public enum ShortcutAction: String, Codable, CaseIterable, Sendable {
    case dimmer, brighter, toggle
    public var title: String {
        switch self {
        case .dimmer: return "Dimmer"
        case .brighter: return "Brighter"
        case .toggle: return "On or off"
        }
    }
}

/// A key combination: a virtual key code, Carbon modifier bits, and how to show it.
public struct Shortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var label: String
    public init(keyCode: UInt32, modifiers: UInt32, label: String) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.label = label
    }
}

/// Everything NiteCap remembers. Written to disk the moment it changes, so a restart loses nothing.
public struct Preferences: Codable, Equatable, Sendable {
    public var rung: Rung = .normal(0.5)
    /// Where "on" goes back to.
    public var lastLit: Rung = .normal(0.5)
    public var method: HoldMethod = .steady
    public var floorStep: Int?
    public var rates: [Int: DriftRates] = [:]
    public var functionKeys = true
    public var showOverlay = true
    public var shortcuts: [ShortcutAction: Shortcut] = [:]
    public var displacedMappings: [KeyMapping] = []
    /// Automatic brightness was on before NiteCap took over, so quitting turns it back on.
    public var autoWasOn = false
    public var debugUntil: Date?
    public var hasRunBefore = false
    /// The newest "what's new" note this person has closed.
    public var newsSeen = 0
    /// Ask GitHub once a day whether there is a newer version.
    public var checkForUpdates = true
    /// The version that started an update; the one that opens next says how it went.
    public var updatingFrom: String?
    public static let latestNews = 2
    public var tuning: [Tuner.Result]?

    public init() {}

    enum CodingKeys: String, CodingKey {
        // "rates" held guesses from 0.2.1 and earlier that were wrong, so the name isn't used again.
        case rung, lastLit, method, floorStep, rates = "corrections", functionKeys, showOverlay, shortcuts, displacedMappings
        case autoWasOn, debugUntil, hasRunBefore, newsSeen, tuning, checkForUpdates, updatingFrom
    }

    /// A missing or unreadable entry falls back to its default instead of losing the whole file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
        rung = get(.rung, rung); lastLit = get(.lastLit, lastLit); method = get(.method, method)
        floorStep = get(.floorStep, Int?.none); rates = get(.rates, rates)
        functionKeys = get(.functionKeys, functionKeys); showOverlay = get(.showOverlay, showOverlay)
        shortcuts = get(.shortcuts, shortcuts); displacedMappings = get(.displacedMappings, displacedMappings)
        autoWasOn = get(.autoWasOn, autoWasOn); debugUntil = get(.debugUntil, Date?.none)
        hasRunBefore = get(.hasRunBefore, hasRunBefore); newsSeen = get(.newsSeen, newsSeen)
        checkForUpdates = get(.checkForUpdates, checkForUpdates); updatingFrom = get(.updatingFrom, String?.none); tuning = get(.tuning, [Tuner.Result]?.none)
    }

    public static func load(from url: URL) -> Preferences {
        guard let data = try? Data(contentsOf: url) else { return Preferences() }
        return (try? JSONDecoder().decode(Preferences.self, from: data)) ?? Preferences()
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public var debugOn: Bool { debugUntil.map { $0 > Date() } ?? false }
}
