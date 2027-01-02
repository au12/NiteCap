import Foundation
import NiteCapCore

struct Snapshot: Equatable {
    var status: EngineStatus = .starting
    var rung: Rung = .off
    var ladder = Ladder(floorStep: Ladder.defaultFloorStep)
    var rates: [Int: DriftRates] = [:]
}

/// Runs the engine on its own queue and tells the app, on the main one, what changed.
final class EngineHost {
    let port: BacklightPort
    private let queue = DispatchQueue(label: "com.au12.nitecap.engine", qos: .userInteractive)
    private var engine: BacklightEngine!
    private var timer: DispatchSourceTimer?
    private var last = Snapshot()
    private let trace: Trace
    private var lastStep: Int?
    private let lock = NSLock()
    /// The newest choice not yet with the engine. Holding a key makes them faster than macOS takes them, and only
    /// the last one matters.
    private var waiting: Rung?
    private var choices = 0
    private var choicesDone = 0

    var onChange: (Snapshot) -> Void = { _ in }
    var onAdopt: (Rung) -> Void = { _ in }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    init(port: BacklightPort, preferences p: Preferences, trace: Trace) {
        self.port = port
        self.trace = trace
        engine = BacklightEngine(port: port, rung: p.rung, floorStep: p.floorStep, rates: p.rates) { trace.add($0, $1) }
        engine.onAdopt = { [weak self] rung in
            guard let self else { return }
            let done = self.choicesDone
            DispatchQueue.main.async {
                // A key pressed in the meantime counts for more than what Control Center did before it.
                if self.lock.withLock({ self.choices == done }) { self.onAdopt(rung) }
            }
        }
        engine.onCommand = { trace.detail("send", $0) }
        last = snapshot()
    }

    var current: Snapshot { queue.sync { snapshot() } }

    func start() {
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.schedule(deadline: .now())
        timer.resume()
    }

    private func tick() {
        let now = Self.now
        let wait = engine.tick(now: now)
        if trace.isDebug {
            let step = port.step()
            if step != lastStep { trace.detail("step", "\(lastStep.map(String.init) ?? "?") to \(step.map(String.init) ?? "?")"); lastStep = step }
        }
        publish()
        timer?.schedule(deadline: .now() + wait, leeway: .milliseconds(wait > 0.1 ? 20 : 1))
    }

    private func snapshot() -> Snapshot {
        Snapshot(status: engine.status, rung: engine.rung, ladder: engine.ladder, rates: engine.rates)
    }

    private func publish() {
        let s = snapshot()
        guard s != last else { return }
        last = s
        DispatchQueue.main.async { self.onChange(s) }
    }

    /// Runs something on the engine, then looks at the hardware straight away.
    private func act(_ work: @escaping (BacklightEngine, Double) -> Void) {
        queue.async {
            work(self.engine, Self.now)
            self.publish()
            self.timer?.schedule(deadline: .now())
        }
    }

    func select(_ rung: Rung) {
        let queued = lock.withLock { () -> Bool in
            defer { waiting = rung; choices += 1 }
            return waiting != nil
        }
        guard !queued else { return }
        act { [weak self] e, now in
            guard let self else { return }
            let (rung, count) = self.lock.withLock { () -> (Rung?, Int) in defer { self.waiting = nil }; return (self.waiting, self.choices) }
            self.choicesDone = count
            if let rung { e.select(rung, now: now) }
        }
    }
    func sleep() {
        // Waits, so the light is off before the Mac is.
        queue.sync { self.engine.sleep(now: Self.now); self.publish() }
    }
    func wake() { act { e, now in e.wake(now: now) } }
    func release(restoreAuto: Bool) {
        queue.sync {
            self.timer?.cancel()
            self.timer = nil
            self.engine.release(restoreAuto: restoreAuto)
        }
    }

    func facts() -> Facts {
        queue.sync {
            var f = Facts()
            f.keyboardFound = (port as? MacKeyboard)?.connected ?? true
            f.step = port.step()
            f.stepReadable = f.step != nil
            f.level = port.level()
            f.status = engine.status
            f.rungName = engine.ladder.name(engine.rung)
            f.wantsDim = engine.rung.isDim
            f.score = engine.score
            f.bridge = (port as? MacKeyboard)?.summary ?? "Demo keyboard"
            return f
        }
    }
}
