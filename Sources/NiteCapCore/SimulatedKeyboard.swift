import Foundation

/// A made-up keyboard for tests and demo mode. Its light moves the way a hardware fade does:
/// in a straight line from where it is to where it's sent, over the time it's given.
public final class SimulatedKeyboard: BacklightPort {
    public struct Quirks {
        /// Steps the light jumps when a fade starts.
        public var kick = 0.0
        /// The light runs this many times faster than a straight fade, each way.
        public var downSpeed = 1.0
        public var upSpeed = 1.0
        /// Seconds from a command to the light following it.
        public var latency = 0.03
        public var floorStep = 58
        public init() {}
    }

    public var clock: () -> Double
    public var quirks: Quirks
    public var refuseNext = 0
    public var connected = true
    public var stepReadable = true
    /// The room is bright enough for macOS to turn the light off.
    public var brightRoom = false
    /// Seen on a real MacBook: also true whenever the light was sent to off.
    public var isSuppressed: Bool { brightRoom || requested == 0 }
    public var isIdleDimmed = false
    /// Seen on a real MacBook: with the screen asleep, turning up and then off left the slow fade to off running.
    /// Why isn't known, so this can play each reason.
    public enum ScreenOff { case no, needsAPause, ignoresMinimum, ignoresEverythingUp }
    public var screenOff = ScreenOff.no
    private var lastSet = (at: -Double.infinity, before: Float(0))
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
    private var coming: [(at: Double, value: Float, seconds: Double)] = []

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
        let now = clock()
        while let next = coming.first, next.at <= now { coming.removeFirst(); begin(next.value, next.seconds, at: next.at) }
        return light(at: now)
    }

    private func light(at time: Double) -> Double {
        guard duration > 0 else { return to }
        return from + (to - from) * min(max((time - start) / duration, 0), 1)
    }

    private func begin(_ value: Float, _ seconds: Double, at time: Double) {
        let here = light(at: time)
        to = steps(value)
        from = max(here + (to < here ? -quirks.kick : to > here ? quirks.kick : 0), 0)
        start = time
        duration = seconds / (to < here ? quirks.downSpeed : quirks.upSpeed)
    }

    public func reconnect() -> Bool { reconnects += 1; return connected }

    public func set(_ value: Float, fadeMs: Int) -> Bool {
        guard connected else { return false }
        if refuseNext > 0 { refuseNext -= 1; return false }
        commands += 1
        // macOS won't rest between off and its minimum.
        let v = value <= 0 ? 0 : max(value, Ladder.macMinimum)
        // Both seen on a real MacBook: a fade to where it's already headed changes nothing, and the length keeps 16 bits.
        let now = clock()
        switch screenOff {
        case .no: break
        case .needsAPause:
            // The newer of two quick commands replaces the older one, as if it never came.
            if now - lastSet.at < 0.05 { requested = lastSet.before; coming.removeAll { $0.at > now } }
        case .ignoresMinimum: if v == Ladder.macMinimum { return true }
        case .ignoresEverythingUp: if v > 0 { return true }
        }
        lastSet = (now, requested)
        guard v != requested else { return true }
        requested = v
        _ = light
        coming.append((clock() + quirks.latency, v, Double(fadeMs % 65_536) / 1000))
        return true
    }

    public func level() -> Float? { connected ? requested : nil }
    public func step() -> Int? {
        guard stepReadable else { return nil }
        return brightRoom ? 0 : Int((light + 0.5).rounded(.down))
    }
    public func suspendIdleDimming(_ on: Bool) { idleSuspended = on }

    /// Another app, or Control Center, sets the brightness.
    public func setFromOutside(_ value: Float) { _ = set(value, fadeMs: 350) }
    /// What sleep does: everything off, and a new start after.
    public func loseLight() { coming = []; from = 0; to = 0; duration = 0; requested = 0 }
}
