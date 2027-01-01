import Foundation

/// The keyboard backlight as the engine sees it: the real one on a Mac, a simulated one in tests and demo mode.
public protocol BacklightPort: AnyObject {
    /// Finds the keyboard again. Its ID can change across sleep.
    func reconnect() -> Bool
    /// Fades to a level, 0...1. Returns false when macOS refused.
    func set(_ value: Float, fadeMs: Int) -> Bool
    /// The level macOS believes it is at.
    func level() -> Float?
    /// The hardware step right now, or nil when this Mac doesn't say.
    func step() -> Int?
    /// macOS has the light off because the room is bright.
    var isSuppressed: Bool { get }
    /// macOS has the light off because nobody has typed for a while.
    var isIdleDimmed: Bool { get }
    var autoBrightness: Bool { get set }
    func suspendIdleDimming(_ on: Bool)
    /// "Turn keyboard backlight off after inactivity", in seconds; 0 is never.
    var idleTimeout: Double { get }
    /// Seconds since the last key, click or pointer move.
    var idleSeconds: Double { get }
}
