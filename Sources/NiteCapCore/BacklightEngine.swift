import Foundation

public enum EngineStatus: Equatable, Sendable {
    case starting
    /// macOS holds the level by itself.
    case normal
    case moving
    case holding
    case asleep
    case idleOff
    case suppressed
    case failed(String)
}

/// Gets the backlight to the chosen level and keeps it there, through sleep, wake and errors.
/// Not thread safe: call it from one queue, with a clock that never goes back.
public final class BacklightEngine {
    private enum Phase {
        case start
        case normal
        case toFloor(since: Double)
        case toStep(since: Double, up: Bool)
        case hold
        case asleep
        case idleOff
        case suppressed
        case failed(retryAt: Double)
    }

    private let port: BacklightPort
    private let log: (String, String) -> Void
    /// Every command, for debug mode.
    public var onCommand: ((String) -> Void)?
    /// What macOS was last sent to; nil when something else may have moved it.
    private var sentTo: Float?
    private var phase: Phase = .start
    private var hold: HoldController?
    private var attempts = 0
    private var insistUntil = 0.0
    private var nextNormalCheck = 0.0
    private var seenElsewhere: Float?
    private var seenHighStep = 0
    private var zeroSince: Double?
    private var lastLook: Int?
    private var failure = ""
    private var wokeAt = -Double.infinity
    private var selectedAt = -Double.infinity
    private var fadeTime = 350
    private var idleSuspended: Bool?
    private var autoCheckedAt = -Double.infinity

    public private(set) var rung: Rung
    public private(set) var ladder: Ladder
    public private(set) var rates: [Int: DriftRates]
    public var method: HoldMethod {
        didSet { if method != oldValue, rung.isDim { beginHold() } }
    }
    /// Called when somebody changed the brightness outside NiteCap and the engine followed.
    public var onAdopt: ((Rung) -> Void)?
    public var onLearn: (() -> Void)?

    public init(port: BacklightPort, rung: Rung, method: HoldMethod, floorStep: Int?, rates: [Int: DriftRates],
                log: @escaping (String, String) -> Void = { _, _ in }) {
        self.port = port
        self.rung = rung
        self.method = method
        self.rates = rates
        self.log = log
        ladder = Ladder(floorStep: floorStep ?? Ladder.defaultFloorStep, dimAvailable: port.step() != nil)
    }

    public var status: EngineStatus {
        switch phase {
        case .start: return .starting
        case .normal: return .normal
        case .toFloor, .toStep: return .moving
        case .hold: return .holding
        case .asleep: return .asleep
        case .idleOff: return .idleOff
        case .suppressed: return .suppressed
        case .failed: return .failed(failure)
        }
    }

    public var score: HoldScore? { hold?.score }
    public func resetScore() { if rung.isDim, case .hold = phase { beginHold() } }

    // MARK: Commands

    public func select(_ new: Rung, now: Double) {
        rung = ladder.rungs[ladder.index(of: new)]
        log("level", "chosen: \(ladder.name(rung))")
        attempts = 0
        // Keys held down change the level many times a second; shorter fades keep the light with them.
        fadeTime = now - selectedAt < 0.3 ? 120 : 350
        selectedAt = now
        // Still dark for sleep: remember it, and apply it on wake.
        if case .asleep = phase { return }
        insistUntil = now + 3
        // Already on the way down to the minimum, which comes first for every dim level.
        if rung.isDim, case .toFloor = phase { return }
        apply(now)
    }

    public func sleep(now: Double) {
        if case .asleep = phase { return }
        log("power", "going to sleep at \(ladder.name(rung))")
        saveRates()
        hold = nil
        if rung.isDim {
            _ = send(0, 350)
            suspendIdle(false)
        }
        phase = .asleep
    }

    public func wake(now: Double) {
        // Two notices arrive for one wake, a moment apart.
        if case .asleep = phase {} else if now - wokeAt < 1.5 { return }
        wokeAt = now
        fadeTime = 350
        sentTo = nil
        let found = reconnect()
        log("power", "awake, keyboard \(found ? "found" : "not found yet"), restoring \(ladder.name(rung))")
        attempts = 0
        insistUntil = now + 8
        apply(now)
    }

    /// Hands the keyboard back to macOS at a level it can hold.
    public func release(restoreAuto: Bool) {
        saveRates()
        if rung.isDim { _ = send(Ladder.macMinimum, 350) }
        suspendIdle(false)
        if restoreAuto { port.autoBrightness = true }
        log("engine", "released the keyboard")
    }

    // MARK: Clockwork

    /// Does what is due and returns how many seconds to wait before the next call.
    public func tick(now: Double) -> Double {
        switch phase {
        case .start:
            _ = reconnect()
            insistUntil = now + 8
            apply(now)
            return 0.01
        case .asleep:
            return 5
        case .failed(let retryAt):
            if now >= retryAt {
                _ = reconnect()
                if attempts >= 5 { attempts = 4 }
                apply(now)
                return 0.01
            }
            return max(0.05, min(retryAt - now, 1))
        case .suppressed:
            if port.isSuppressed, port.step() == 0 { return 1 }
            log("light", "room is darker, light back on")
            apply(now)
            return 0.01
        case .idleOff:
            if port.idleSeconds < max(1, port.idleTimeout * 0.5) {
                log("idle", "input, light back on")
                insistUntil = now + 3
                apply(now)
                return 0.01
            }
            return 0.1
        case .normal:
            return tickNormal(now)
        case .toFloor(let since):
            return tickToFloor(now, since)
        case .toStep(let since, let up):
            return tickToStep(now, since, up)
        case .hold:
            return tickHold(now)
        }
    }

    private func reconnect() -> Bool {
        sentTo = nil
        idleSuspended = nil
        autoCheckedAt = -Double.infinity
        return port.reconnect()
    }

    private func suspendIdle(_ on: Bool) {
        guard idleSuspended != on else { return }
        port.suspendIdleDimming(on)
        idleSuspended = on
    }

    /// macOS ignores a fade to where it's already headed, whatever its length. Turning the other way first makes it listen.
    private func send(_ value: Float, _ milliseconds: Int) -> Bool {
        if value <= Ladder.macMinimum, sentTo == nil || sentTo == value {
            let other = value == 0 ? Ladder.macMinimum : 0
            guard port.set(other, fadeMs: Fade.longest) else { sentTo = nil; return false }
        }
        let ok = port.set(value, fadeMs: milliseconds)
        sentTo = ok ? value : nil
        onCommand?("to \(value) in \(milliseconds) ms\(ok ? "" : ", refused")")
        return ok
    }

    private func apply(_ now: Double) {
        saveRates()
        hold = nil
        seenElsewhere = nil
        zeroSince = nil
        if now - autoCheckedAt > 2 {
            autoCheckedAt = now
            if port.autoBrightness { port.autoBrightness = false; log("engine", "automatic brightness off") }
        }
        switch rung {
        case .off:
            // Through the minimum first, so the light fades out instead of cutting out.
            suspendIdle(false)
            let ok = send(Ladder.macMinimum, fadeTime) && send(0, fadeTime)
            settled(ok, now)
        case .normal(let value):
            suspendIdle(false)
            settled(send(value, fadeTime), now)
        case .dim(let target):
            guard let step = port.step() else { return retry("the hardware step can't be read", now) }
            suspendIdle(true)
            if step > ladder.floorStep {
                guard send(Ladder.macMinimum, fadeTime) else { return retry("macOS refused the level", now) }
                phase = .toFloor(since: now)
            } else if step == target {
                beginHold()
            } else {
                startToStep(now, up: step < target)
            }
        }
    }

    private func settled(_ ok: Bool, _ now: Double) {
        guard ok else { return retry("macOS refused the level", now) }
        phase = .normal
        nextNormalCheck = now + 0.6
    }

    /// Looks for the keyboard again and retries, quickly at first, then every 15 seconds.
    private func retry(_ why: String, _ now: Double) {
        attempts += 1
        log("error", "\(why) (try \(attempts))")
        failure = why.prefix(1).uppercased() + why.dropFirst()
        saveRates()
        hold = nil
        if attempts < 5 {
            phase = .failed(retryAt: now + 0.3 * Double(attempts))
        } else {
            if rung.isDim { _ = send(Ladder.macMinimum, 350) }
            phase = .failed(retryAt: now + 15)
        }
    }

    private func startToStep(_ now: Double, up: Bool) {
        guard send(up ? Ladder.macMinimum : 0, fadeTime) else { return retry("macOS refused the level", now) }
        phase = .toStep(since: now, up: up)
        lastLook = nil
    }

    private func beginHold() {
        guard case .dim(let target) = rung else { return }
        hold = HoldController(target: target, floorStep: ladder.floorStep, method: method, rates: rates[target] ?? .init())
        phase = .hold
        attempts = 0
        zeroSince = nil
        seenHighStep = 0
    }

    private func saveRates() {
        guard let hold, rates[hold.target] != hold.rates else { return }
        rates[hold.target] = hold.rates
        onLearn?()
    }

    private func tickNormal(_ now: Double) -> Double {
        guard now >= nextNormalCheck else { return nextNormalCheck - now }
        let insisting = now < insistUntil
        nextNormalCheck = now + (insisting ? 0.5 : 2)
        let wanted: Float
        switch rung {
        case .off: wanted = 0
        case .normal(let v): wanted = v
        case .dim: return 2
        }
        if port.isSuppressed || port.isIdleDimmed { seenElsewhere = nil; return nextNormalCheck - now }
        guard let level = port.level() else { retry("the level can't be read", now); return 0.1 }
        if abs(level - wanted) < 0.012 {
            attempts = 0
            seenElsewhere = nil
            if rung == .normal(Ladder.macMinimum), let step = port.step(), step > 2, abs(step - ladder.floorStep) > 1 { learnFloor(step) }
            return nextNormalCheck - now
        }
        if insisting {
            log("level", "macOS moved it to \(level), setting it again")
            sentTo = nil
            let ok = send(wanted, 350)
            if !ok { retry("macOS refused the level", now) }
            return 0.5
        }
        // Somebody used Control Center. Two equal looks in a row, so a fade in progress doesn't count.
        guard port.idleSeconds < 6 else { seenElsewhere = nil; return nextNormalCheck - now }
        if let seen = seenElsewhere, abs(seen - level) < 0.004 {
            adopt(ladder.nearestNormal(to: level), now)
        } else {
            seenElsewhere = level
            nextNormalCheck = now + 0.5
        }
        return nextNormalCheck - now
    }

    private func adopt(_ new: Rung, _ now: Double) {
        log("level", "changed outside NiteCap to \(ladder.name(new))")
        saveRates()
        hold = nil
        suspendIdle(false)
        rung = new
        sentTo = nil
        phase = .normal
        seenElsewhere = nil
        nextNormalCheck = now + 2
        onAdopt?(new)
    }

    private func learnFloor(_ step: Int) {
        log("engine", "the macOS minimum is step \(step) on this Mac (was \(ladder.floorStep))")
        ladder = Ladder(floorStep: step)
        rates = [:]
        onLearn?()
    }

    private func tickToFloor(_ now: Double, _ since: Double) -> Double {
        guard let step = port.step() else { retry("the hardware step can't be read", now); return 0.1 }
        // Wait for the fade to finish: two equal looks at a level near the minimum.
        let still = step == lastLook
        lastLook = step
        if now - since > Double(fadeTime) / 1000 + 0.1, still, step <= ladder.floorStep + 3 {
            if abs(step - ladder.floorStep) > 1, step > 2 {
                learnFloor(step)
                rung = ladder.rungs[ladder.index(of: rung)]
            }
            startToStep(now, up: false)
            return 0.005
        }
        if now - since > 2 {
            // Never got near the step we expect, so this Mac counts differently. Measure it.
            if let level = port.level(), abs(level - Ladder.macMinimum) < 0.005, step > 2, step < 400 {
                learnFloor(step)
                rung = ladder.rungs[ladder.index(of: rung)]
                startToStep(now, up: false)
                return 0.005
            }
            if step == 0, port.isSuppressed { return suppressed() }
            retry("the light didn't come down to the minimum (step \(step))", now)
        }
        return 0.02
    }

    private func tickToStep(_ now: Double, _ since: Double, _ up: Bool) -> Double {
        guard case .dim(let target) = rung, let step = port.step() else {
            retry("the hardware step can't be read", now)
            return 0.1
        }
        // The full-speed fade covers several steps before a new command takes hold, so hand over early.
        if lastLook == nil { lastLook = step }
        let pace = Double(abs((up ? ladder.floorStep : 0) - (lastLook ?? step))) / (Double(fadeTime) / 1000)
        let early = Int((pace * 0.05).rounded(.up)) + 1
        if up ? step >= target - early : step <= target + early {
            beginHold()
            return tickHold(now)
        }
        if now - since > 2 {
            if step == 0, port.isSuppressed { return suppressed() }
            retry("the light stopped at step \(step) on the way to \(target)", now)
            return 0.1
        }
        return 0.005
    }

    /// macOS also says "suppressed" when it was simply sent to off, so this counts only when the light is out,
    /// and it's sent to the minimum while waiting: then the answer is about the room.
    private func suppressed() -> Double {
        log("light", "macOS has the light off in a bright room")
        _ = send(Ladder.macMinimum, 350)
        phase = .suppressed
        return 1
    }

    private func tickHold(_ now: Double) -> Double {
        guard var controller = hold else { apply(now); return 0.01 }
        guard let step = port.step() else { retry("the hardware step can't be read", now); return 0.1 }

        if port.idleTimeout > 0, port.idleSeconds >= port.idleTimeout {
            log("idle", "no input for \(Int(port.idleSeconds)) s, light off")
            saveRates()
            hold = nil
            _ = send(0, 500)
            phase = .idleOff
            return 0.1
        }
        // Dark although it should be lit: a bright room, or the keyboard went away.
        if step == 0 {
            let since = zeroSince ?? now
            zeroSince = since
            if now - since > 1.5 {
                saveRates()
                hold = nil
                if port.isSuppressed { return suppressed() }
                retry("the light went out", now)
                return 0.1
            }
        } else {
            zeroSince = nil
        }
        // Far above the minimum: something else set it.
        if step > ladder.floorStep + 2 {
            seenHighStep += 1
            if now < insistUntil { hold = nil; apply(now); return 0.01 }
            if seenHighStep > 20, let level = port.level() { adopt(ladder.nearestNormal(to: level), now); return 0.5 }
            return 0.05
        }
        seenHighStep = 0

        if let fade = controller.tick(now: now, step: step) {
            if !send(fade.direction == .up ? Ladder.macMinimum : 0, fade.milliseconds) {
                retry("macOS refused the level", now)
                return 0.1
            }
        }
        hold = controller
        return controller.pollInterval
    }
}
