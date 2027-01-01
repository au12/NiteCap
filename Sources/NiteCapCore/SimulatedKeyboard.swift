import Foundation

/// A made-up keyboard for tests and demo mode. Its light moves the way a hardware fade does:
/// in a straight line from where it is to where it's sent, over the time it's given.
public final class SimulatedKeyboard: BacklightPort {
    public struct Quirks {
        /// Steps the light jumps when a fade starts. Real hardware may do some of this.
        public var kick = 0.0
        /// Longer fades than this are cut to it, which would defeat "Freeze".
        public var longestFadeMs = Int.max
        /// Every fade runs this many times faster than asked.
        public var speed = 1.0
        public var floorStep = 13
        public init() {}
    }

    public var clock: () -> Double
    public var quirks: Quirks
    public var refuseNext = 0
    public var connected = true
    public var stepReadable = true
    public var isSuppressed = false
    public var isIdleDimmed = false
    public var autoBrightness = false
    public var idleTimeout = 0.0
    public var idleSeconds = 0.0
    public private(set) var idleSuspended = false
    public private(set) var commands = 0
    public private(set) var reconnects = 0

    private var from: Double
    private var to: Double
    private var start: Double
    private var duration = 0.0
    private var requested: Float

    public init(clock: @escaping () -> Double, level: Float = 0.5, quirks: Quirks = .init()) {
        self.clock = clock
        self.quirks = quirks
        requested = level
        start = clock()
        from = 0
        to = 0
        from = steps(level)
        to = from
    }

    private func steps(_ value: Float) -> Double { Double(value / Ladder.macMinimum) * Double(quirks.floorStep) }

    /// The light itself, in hardware steps with a fraction.
    public var light: Double {
        guard duration > 0 else { return to }
        let t = min(max((clock() - start) / duration, 0), 1)
        return from + (to - from) * t
    }

    public func reconnect() -> Bool { reconnects += 1; return connected }

    public func set(_ value: Float, fadeMs: Int) -> Bool {
        guard connected else { return false }
        if refuseNext > 0 { refuseNext -= 1; return false }
        commands += 1
        // macOS won't rest between off and its minimum.
        let v = value <= 0 ? 0 : max(value, Ladder.macMinimum)
        let now = light
        requested = v
        to = steps(v)
        from = now + (to < now ? -quirks.kick : to > now ? quirks.kick : 0)
        start = clock()
        duration = Double(min(fadeMs, quirks.longestFadeMs)) / 1000 / quirks.speed
        return true
    }

    public func level() -> Float? { connected ? requested : nil }
    public func step() -> Int? {
        guard stepReadable else { return nil }
        return isSuppressed ? 0 : Int((light + 0.5).rounded(.down))
    }
    public func suspendIdleDimming(_ on: Bool) { idleSuspended = on }

    /// Another app, or Control Center, sets the brightness.
    public func setFromOutside(_ value: Float) { _ = set(value, fadeMs: 350) }
    /// What sleep does: everything off, and a new start after.
    public func loseLight() { from = 0; to = 0; duration = 0; requested = 0 }
}
