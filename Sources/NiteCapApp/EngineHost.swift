import Foundation
import NiteCapCore

struct Snapshot: Equatable {
    var status: EngineStatus = .starting
    var rung: Rung = .off
    var ladder = Ladder(floorStep: Ladder.defaultFloorStep)
    var method: HoldMethod = .steady
    var rates: [Int: DriftRates] = [:]
    var tuning: Double?
}

/// Runs the engine on its own queue and tells the app, on the main one, what changed.
final class EngineHost {
    let port: BacklightPort
    private let queue = DispatchQueue(label: "com.au12.nitecap.engine", qos: .userInteractive)
    private var engine: BacklightEngine!
    private var timer: DispatchSourceTimer?
    private var tuner: Tuner?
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
    var onTuned: ([Tuner.Result]?, String?) -> Void = { _, _ in }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    init(port: BacklightPort, preferences p: Preferences, trace: Trace) {
        self.port = port
        self.trace = trace
        engine = BacklightEngine(port: port, rung: p.rung, method: p.method, floorStep: p.floorStep, rates: p.rates) { trace.add($0, $1) }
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
        let tuning = tuner != nil
        if let tuner {
            tuner.tick(now: now)
            if tuner.isDone { finishTuning(tuner) }
        }
        if trace.isDebug {
            let step = port.step()
            if step != lastStep { trace.detail("step", "\(lastStep.map(String.init) ?? "?") to \(step.map(String.init) ?? "?")"); lastStep = step }
        }
        publish()
        // Tuning changes the level between two ticks, so the engine's own wait may be out of date.
        let capped = tuning ? min(wait, 0.01) : wait
        timer?.schedule(deadline: .now() + capped, leeway: .milliseconds(capped > 0.1 ? 20 : 1))
    }

    private func snapshot() -> Snapshot {
        Snapshot(status: engine.status, rung: engine.rung, ladder: engine.ladder, method: engine.method,
                 rates: engine.rates, tuning: tuner?.progress)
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
            self.stopTuning(now)
            if let rung { e.select(rung, now: now) }
        }
    }
    func setMethod(_ method: HoldMethod) { act { e, _ in e.method = method } }
    func sleep() {
        // Waits, so the light is off before the Mac is.
        queue.sync { self.stopTuning(Self.now); self.engine.sleep(now: Self.now); self.publish() }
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

    // MARK: Tuning

    func tune() {
        act { [weak self] e, now in
            guard let self else { return }
            guard let tuner = Tuner(engine: e) else {
                DispatchQueue.main.async { self.onTuned(nil, "This Mac has no extra-dim levels to tune.") }
                return
            }
            self.trace.add("tune", "started")
            tuner.tick(now: now)
            self.tuner = tuner
        }
    }
    func cancelTuning() { act { [weak self] _, now in self?.stopTuning(now) } }

    private func stopTuning(_ now: Double) {
        guard let tuner else { return }
        tuner.cancel(now: now)
        finishTuning(tuner)
    }
    private func finishTuning(_ tuner: Tuner) {
        self.tuner = nil
        let results = tuner.results, trouble = tuner.trouble
        for r in results ?? [] {
            trace.add("tune", String(format: "%@: %.1f slips/min, %.1f%% on the step", r.method.title, r.slipsPerMinute, r.onTargetPercent))
        }
        if let trouble { trace.add("tune", trouble) }
        DispatchQueue.main.async { self.onTuned(results, trouble) }
    }
}
