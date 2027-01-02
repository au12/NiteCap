import Foundation

/// How a level under the macOS minimum is held.
public enum HoldMethod: String, Codable, CaseIterable, Sendable {
    /// Works out where the light is inside its step and turns around before it slips out.
    case steady
    /// Lets the light drift the slow way and only steps in when it slips. Fewer commands, more slips.
    case freeze
    /// Turns around on a fixed beat, whatever the hardware says. Kept to compare against.
    case timed

    public var title: String {
        switch self {
        case .steady: return "Steady"
        case .freeze: return "Hands off"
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

    /// macOS keeps a fade's length in 16 bits: 500,000 ms came out as 41,248 on a real MacBook. This is the longest there is.
    public static let longest = 65_535
}

/// How much faster or slower the light drifts on this Mac than a straight fade would: 1 is exactly as expected.
public struct DriftRates: Codable, Equatable, Sendable {
    public var down: Double
    public var up: Double
    public init(down: Double = 1, up: Double = 1) { self.down = down; self.up = up }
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
/// A fade is a straight line from where the light is to where it's sent, so its speed is known: the distance over
/// the time. That says where the light sits inside its step, and when to turn around. Each slip corrects the
/// estimate. This has no clock and no hardware of its own: `tick` takes the time and the step and answers with a fade.
public struct HoldController {
    static let timedLeg = 2.0
    /// From asking for a fade to seeing the light follow it.
    static let latency = 0.03
    static let margin = 0.22

    public let target: Int
    public let floorStep: Int
    public let method: HoldMethod
    public private(set) var rates: DriftRates
    public private(set) var score = HoldScore()

    /// Where the light sits inside the step: 0 at its lower edge, 1 at its upper edge. Nil when unknown.
    private(set) var position: Double?
    /// How far it has moved each way, by estimate, since an edge last told us where it is.
    private var wentDown = 0.0
    private var wentUp = 0.0
    private var fade: Fade?
    private var previous: Fade?
    private var straight = 0.0
    private var previousStraight = 0.0
    private var fadeStarted = 0.0
    private var lastTick: Double?
    private var lastStep: Int?
    private var slippedAt: Double?
    private var hurrying = false

    public init(target: Int, floorStep: Int, method: HoldMethod, rates: DriftRates = .init()) {
        self.target = target
        self.floorStep = floorStep
        self.method = method
        self.rates = rates
    }

    /// Counts afresh, but still knows where the light is: forgetting that costs a slip.
    public mutating func resetScore() { score = HoldScore() }

    /// Steps per second now, going down negative, with what was learned about slow drift. A quick fade does what it's told.
    private func speed(_ fade: Fade?, _ straight: Double) -> Double {
        guard let fade else { return 0 }
        return fade.milliseconds < Fade.longest ? straight : straight * (fade.direction == .down ? rates.down : rates.up)
    }

    /// A fade's own speed: from where the light is to its end, over its time.
    private func straightSpeed(_ fade: Fade, from step: Int) -> Double {
        let here = step == target ? Double(target) - 0.5 + (position ?? 0.5) : Double(step) + (step > target ? -0.5 : 0.5)
        return ((fade.direction == .down ? 0 : Double(floorStep)) - here) / (Double(fade.milliseconds) / 1000)
    }

    /// The fade that covers this many steps a second.
    private func fade(_ direction: Direction, stepsPerSecond: Double, from step: Int) -> Fade {
        let distance = Double(max(direction == .down ? step : floorStep - step, 1))
        return Fade(direction, min(max(Int(distance / stepsPerSecond * 1000), 350), Fade.longest))
    }

    public mutating func tick(now: Double, step: Int) -> Fade? {
        let from = lastTick ?? now
        defer { lastTick = now; lastStep = step }
        score.seconds += now - from
        if (lastStep ?? step) == target { score.onTarget += now - from }
        if let p = position {
            // The old fade runs on for a moment after a new one is sent.
            let turn = min(max(fadeStarted + Self.latency, from), now)
            let moves = [speed(previous, previousStraight) * (turn - from), speed(fade, straight) * (now - turn)]
            position = p + moves[0] + moves[1]
            for move in moves { if move < 0 { wentDown -= move } else { wentUp += move } }
        }
        if step != target, lastStep == target {
            score.slips += 1
            slippedAt = now
            if fade?.milliseconds == Fade.longest { learn(low: step < target) }
            position = nil
            (wentDown, wentUp) = (0, 0)
        }
        let next: Fade
        if step != target { next = comeBack(now, step) }
        else {
            if let lastStep, lastStep != target { position = lastStep > target ? 1 : 0; (wentDown, wentUp) = (0, 0) }
            slippedAt = nil
            // Still on the step, so the estimate can't be past its edges.
            if let p = position { position = min(max(p, 0), 1) }
            next = stay(now)
        }
        guard next != fade else { return nil }
        previous = fade
        previousStraight = straight
        straight = straightSpeed(next, from: step)
        fade = next
        fadeStarted = now
        score.commands += 1
        return next
    }

    /// A slip shows where the light really was. Each way takes the blame for its share of the trip since the last
    /// time that was known: after a straight run down, only the speed down can have been wrong.
    private mutating func learn(low: Bool) {
        guard let p = position, wentDown + wentUp > 0.05 else { return }
        // Never learn nothing: it did slip.
        let error = low ? min(-p, -0.03) : max(1 - p, 0.03)
        let share = 0.7 * error / max(wentDown * wentDown + wentUp * wentUp, 0.25)
        func corrected(_ rate: Double, _ change: Double) -> Double { min(max(rate * (1 + min(max(change, -0.25), 0.25)), 0.4), 2.5) }
        rates.down = corrected(rates.down, -share * wentDown)
        rates.up = corrected(rates.up, share * wentUp)
    }

    private mutating func comeBack(_ now: Double, _ step: Int) -> Fade {
        defer { hurrying = abs(step - target) > 2 }
        let direction: Direction = step < target ? .up : .down
        let off = abs(step - target)
        // Just over the edge, the slowest fade is back in a moment. Hurry only when it isn't.
        if off == 1, let slippedAt, now - slippedAt < 0.2 { return Fade(direction, Fade.longest) }
        let wanted = fade(direction, stepsPerSecond: off > 2 ? 25 : slippedAt != nil ? 1.5 : 5, from: step)
        // A fade's speed stays the same as it goes, so one already under way in the right direction will do.
        if let fade, fade.direction == direction, fade.milliseconds < Fade.longest, hurrying == (off > 2) { return fade }
        return wanted
    }

    private func stay(_ now: Double) -> Fade {
        guard let fade else { return Fade(slowWay, Fade.longest) }
        if method == .timed {
            // Both ways cover the same distance.
            let down = Self.timedLeg, up = down * Double(target) / Double(max(floorStep - target, 1))
            let over = now - fadeStarted >= (fade.direction == .down ? down : up)
            return Fade(over || fade.milliseconds != Fade.longest ? (fade.direction == .down ? .up : .down) : fade.direction, Fade.longest)
        }
        guard let p = position else { return Fade(fade.direction, Fade.longest) }
        if fade.milliseconds != Fade.longest {
            // Arrived on a quicker fade: carry on to the middle, then slow down.
            let middle = fade.direction == .down ? p <= 0.5 + lead(fade) : p >= 0.5 - lead(fade)
            return middle ? Fade(slowWay, Fade.longest) : fade
        }
        if method == .freeze {
            // In from the edge first, then leave it alone.
            if fade.direction == slowWay { return fade }
            return (fade.direction == .down ? p < 0.3 : p > 0.7) ? Fade(slowWay, Fade.longest) : fade
        }
        if fade.direction == .down, p < Self.margin + lead(fade) { return Fade(.up, Fade.longest) }
        if fade.direction == .up, p > 1 - Self.margin - lead(fade) { return Fade(.down, Fade.longest) }
        return fade
    }

    private func lead(_ fade: Fade) -> Double { min(abs(speed(fade, straight)) * Self.latency, 0.3) }
    /// The direction the light drifts slower in from here.
    private var slowWay: Direction { target * 2 <= floorStep ? .down : .up }

    /// Seconds until the next look at the hardware.
    public var pollInterval: Double {
        guard lastStep == target, let fade, fade.milliseconds == Fade.longest else { return 0.008 }
        guard let p = position, method != .timed else { return 0.03 }
        let left = fade.direction == .down ? p - Self.margin : 1 - Self.margin - p
        return min(max(left / max(abs(speed(fade, straight)), 0.001), 0.01), 0.05)
    }
}
