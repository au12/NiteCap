import Foundation

/// Tries each way of holding an extra-dim level on this Mac, counts how often the light slips, and picks the steadiest.
public final class Tuner {
    public struct Result: Codable, Equatable, Sendable {
        public var method: HoldMethod
        public var slipsPerMinute: Double
        public var onTargetPercent: Double
        public var commandsPerMinute: Double
    }
    public static let settle = 3.0
    public static let measure = 20.0

    private let engine: BacklightEngine
    private let plan: [(HoldMethod, Rung)]
    private let original: (HoldMethod, Rung)
    private var index = -1
    private var began = 0.0
    private var measuring = false
    private var scores: [HoldMethod: HoldScore] = [:]
    public private(set) var results: [Result]?
    public private(set) var trouble: String?

    public init?(engine: BacklightEngine) {
        let dims = engine.ladder.rungs.filter(\.isDim)
        guard let low = dims.dropFirst().first ?? dims.first else { return nil }
        let mid = dims[dims.count / 2]
        self.engine = engine
        original = (engine.method, engine.rung)
        engine.ignoresIdle = true
        plan = HoldMethod.allCases.flatMap { m in [low, mid].map { (m, $0) } }
    }

    public var isDone: Bool { results != nil || trouble != nil }
    public var progress: Double { Double(max(index, 0)) / Double(plan.count) }
    public var seconds: Double { Double(plan.count) * (Self.settle + Self.measure) }

    /// Call after each engine tick.
    public func tick(now: Double) {
        guard !isDone else { return }
        if index < 0 { next(now); return }
        let elapsed = now - began
        if !measuring {
            if case .holding = engine.status, elapsed >= Self.settle {
                engine.resetScore()
                measuring = true
                began = now
            } else if elapsed > Self.settle + 12 {
                trouble = "The light didn't settle. Tune in a dark room, with the keyboard lit."
                restore(now)
            }
            return
        }
        guard case .holding = engine.status else {
            // Idle, sleep or a bright room interrupted this one: do it again.
            measuring = false
            began = now
            return
        }
        if elapsed >= Self.measure, let s = engine.score {
            var sum = scores[plan[index].0] ?? HoldScore()
            sum.seconds += s.seconds; sum.onTarget += s.onTarget; sum.slips += s.slips; sum.commands += s.commands
            scores[plan[index].0] = sum
            next(now)
        }
    }

    public func cancel(now: Double) {
        guard !isDone else { return }
        trouble = "Stopped."
        restore(now)
    }

    private func next(_ now: Double) {
        index += 1
        measuring = false
        began = now
        guard index < plan.count else { return finish(now) }
        engine.method = plan[index].0
        engine.select(plan[index].1, now: now)
    }

    private func restore(_ now: Double) {
        engine.ignoresIdle = false
        engine.method = original.0
        engine.select(original.1, now: now)
    }

    private func finish(_ now: Double) {
        let list = HoldMethod.allCases.compactMap { m in scores[m].map {
            Result(method: m, slipsPerMinute: $0.slipsPerMinute, onTargetPercent: $0.onTargetShare * 100,
                   commandsPerMinute: $0.seconds > 0 ? Double($0.commands) * 60 / $0.seconds : 0)
        } }
        let sorted = list.sorted {
            ($0.slipsPerMinute, -$0.onTargetPercent, $0.commandsPerMinute) < ($1.slipsPerMinute, -$1.onTargetPercent, $1.commandsPerMinute)
        }
        results = sorted
        engine.ignoresIdle = false
        engine.method = sorted.first?.method ?? original.0
        engine.select(original.1, now: now)
    }
}
