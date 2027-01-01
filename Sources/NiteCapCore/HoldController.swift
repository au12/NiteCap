import Foundation

/// How a level under the macOS minimum is held.
public enum HoldMethod: String, Codable, CaseIterable, Sendable {
    /// Follows the hardware step, learns how fast it drifts, and turns around before it slips.
    case steady
    /// Starts a fade so long that it hardly moves, then leaves it alone unless the step slips.
    case freeze
    /// Turns around on a fixed beat, whatever the hardware says. Kept to compare against.
    case timed

    public var title: String {
        switch self {
        case .steady: return "Steady"
        case .freeze: return "Freeze"
        case .timed: return "Timed"
        }
    }
}

public enum Direction: String, Codable, Sendable { case down, up }

/// A fade toward off (`down`) or toward the macOS minimum (`up`).
public struct Fade: Equatable, Sendable {
    public var direction: Direction
    public var milliseconds: Int
    public init(_ direction: Direction, _ milliseconds: Int) { self.direction = direction; self.milliseconds = milliseconds }
}

/// Drift in hardware steps per second during a slow fade, as measured on this Mac.
public struct DriftRates: Codable, Equatable, Sendable {
    public var down: Double?
    public var up: Double?
    public init(down: Double? = nil, up: Double? = nil) { self.down = down; self.up = up }
}

/// What a hold achieved. Lower `slips` is steadier.
public struct HoldScore: Equatable, Sendable {
    public var seconds = 0.0
    public var onTarget = 0.0
    public var slips = 0
    public var commands = 0
    public init() {}
    public var onTargetShare: Double { seconds > 0 ? onTarget / seconds : 0 }
    public var slipsPerMinute: Double { seconds > 0 ? Double(slips) * 60 / seconds : 0 }
}

/// Keeps the backlight on one hardware step between two levels macOS would allow.
///
/// A fade between the macOS minimum and off passes through every step in between, so a slow enough
/// fade sits on the wanted step for a while. This decides when to turn that fade around. It has no
/// clock and no hardware of its own: `tick` takes the time and the step and answers with a fade.
public struct HoldController {
    public static let slowFade = 500_000
    public static let nudgeFade = 20_000
    public static let quickFade = 2_000
    public static let frozenFade = 100_000_000
    static let timedLeg = 2.0

    public let target: Int
    public let floorStep: Int
    public let method: HoldMethod
    public private(set) var rates: DriftRates
    public private(set) var score = HoldScore()

    /// Where the light sits inside the step: 0 at its lower edge, 1 at its upper edge. Nil when unknown.
    private var position: Double?
    private var fade: Fade?
    private var fadeStarted = 0.0
    private var positionAtFade: Double?
    private var lastTick: Double?
    private var lastStep: Int?
    private var centerUntil: Double?
    private var slippedAt = 0.0

    public init(target: Int, floorStep: Int, method: HoldMethod, rates: DriftRates = .init()) {
        self.target = target
        self.floorStep = floorStep
        self.method = method
        self.rates = rates
    }

    /// The last fade sent was refused, so send it again on the next tick.
    public mutating func commandFailed() { fade = nil }

    public mutating func tick(now: Double, step: Int) -> Fade? {
        let dt = lastTick.map { max(0, now - $0) } ?? 0
        defer { lastTick = now; lastStep = step }
        score.seconds += dt
        if (lastStep ?? step) == target { score.onTarget += dt }
        if let lastStep, lastStep == target, step != target { score.slips += 1 }
        if let p = position, let fade, let rate = rate(fade) {
            position = min(max(p + (fade.direction == .up ? rate : -rate) * dt, 0), 1)
        }
        let next = method == .timed ? timed(now, step) : tracked(now, step)
        guard next != fade else { return nil }
        fade = next
        fadeStarted = now
        positionAtFade = position
        score.commands += 1
        return next
    }

    /// Seconds until the next look at the hardware.
    public var pollInterval: Double {
        if lastStep != target || centerUntil != nil { return 0.01 }
        if method == .timed { return 0.05 }
        if let p = position, let fade, let rate = rate(fade), rate > 0, fade.milliseconds != Self.frozenFade {
            let left = (fade.direction == .up ? 1 - p : p) / rate
            return min(max(left / 20, 0.02), 0.2)
        }
        return 0.05
    }

    private func rate(_ fade: Fade) -> Double? {
        let slow = fade.direction == .up ? rates.up : rates.down
        return slow.map { $0 * Double(Self.slowFade) / Double(fade.milliseconds) }
    }

    private func timed(_ now: Double, _ step: Int) -> Fade {
        if step < target { return Fade(.up, Self.slowFade) }
        if step > target { return Fade(.down, Self.slowFade) }
        guard let fade else { return Fade(.down, Self.slowFade) }
        // Both legs cover the same distance: a fade is as long as its time, whatever its length.
        let upLeg = Self.timedLeg * Double(target) / Double(max(floorStep - target, 1))
        let leg = fade.direction == .down ? Self.timedLeg : upLeg
        guard now - fadeStarted >= leg else { return fade }
        return Fade(fade.direction == .down ? .up : .down, Self.slowFade)
    }

    private mutating func tracked(_ now: Double, _ step: Int) -> Fade {
        if step != target { return recover(now, step) }

        if let last = lastStep, last != target {
            // Just came back onto the step, so its edge is where the light is now.
            position = last > target ? 1 : 0
            positionAtFade = position
            fadeStarted = now
            if let fade, fade.milliseconds < Self.slowFade {
                centerUntil = now + 0.15
                // Go on a little way from the edge before slowing down.
                if let rate = rate(fade), rate > 0 { centerUntil = now + min(0.35 / rate, 2) }
                return fade
            }
            if method == .freeze, let fade {
                // Move in from the edge before freezing.
                centerUntil = now + (rate(fade).map { $0 > 0 ? min(0.5 / $0, 20) : 2 } ?? 2)
                return fade
            }
        }
        if let until = centerUntil {
            if now < until, let fade { return fade }
            centerUntil = nil
            if method == .freeze { return Fade(.down, Self.frozenFade) }
        }
        if method == .freeze { return Fade(.down, Self.frozenFade) }

        guard let fade, fade.milliseconds == Self.slowFade else {
            return Fade((position ?? 1) >= 0.5 ? .down : .up, Self.slowFade)
        }
        if let position, rate(fade) != nil {
            if fade.direction == .down, position < 0.25 { return Fade(.up, Self.slowFade) }
            if fade.direction == .up, position > 0.75 { return Fade(.down, Self.slowFade) }
        }
        return fade
    }

    /// Off the step: learn from it, then head back at a speed that suits how far off it is.
    private mutating func recover(_ now: Double, _ step: Int) -> Fade {
        if lastStep == target, let fade, fade.milliseconds == Self.slowFade {
            let took = now - fadeStarted
            let crossedLow = step < target
            // A step that changes right after a command was pushed by the command, not by drift.
            if took > 0.2, crossedLow == (fade.direction == .down) {
                let start = positionAtFade ?? 0.5
                let distance = crossedLow ? start : 1 - start
                let measured = max(distance, 0.05) / took
                if crossedLow { rates.down = blend(rates.down, measured) } else { rates.up = blend(rates.up, measured) }
            }
        }
        centerUntil = nil
        position = nil
        if lastStep == target || lastStep == nil { slippedAt = now }
        // Just over the edge, a slow fade is back in a moment. Only hurry when it isn't.
        let off = abs(step - target), waited = now - slippedAt
        let speed = off > 2 ? Self.quickFade : off == 2 || waited > 0.25 ? Self.nudgeFade : Self.slowFade
        return Fade(step < target ? .up : .down, speed)
    }

    private func blend(_ old: Double?, _ new: Double) -> Double {
        // Lean toward the faster estimate: turning around early is invisible, late is a flicker.
        guard let old else { return new }
        return new > old ? new : old * 0.7 + new * 0.3
    }
}
