import XCTest
@testable import NiteCapCore

final class Rig {
    var now = 100.0
    let keyboard: SimulatedKeyboard
    var engine: BacklightEngine
    var log: [String] = []

    init(level: Float = 0.5, rung: Rung = .normal(0.5), method: HoldMethod = .steady, quirks: SimulatedKeyboard.Quirks = .init(), floorStep: Int? = nil) {
        var time = { 100.0 }
        keyboard = SimulatedKeyboard(clock: { time() }, level: level, quirks: quirks)
        engine = BacklightEngine(port: keyboard, rung: rung, method: method, floorStep: floorStep, rates: [:])
        time = { [unowned self] in self.now }
        keyboard.clock = time
    }
    func run(_ seconds: Double, each: (() -> Void)? = nil) {
        let end = now + seconds
        while now < end {
            let wait = engine.tick(now: now)
            XCTAssertGreaterThan(wait, 0)
            now += max(wait, 0.001)
            each?()
        }
    }
}

final class LadderTests: XCTestCase {
    func testOrderAndSize() {
        let l = Ladder(floorStep: 13)
        XCTAssertEqual(l.rungs.first, .off)
        XCTAssertEqual(l.rungs.last, .normal(1))
        XCTAssertEqual(l.rungs.filter(\.isDim).count, 10)
        XCTAssertEqual(l.rungs.map(\.order), l.rungs.map(\.order).sorted())
        XCTAssertEqual(Set(l.rungs).count, l.rungs.count)
    }
    func testManyFloors() {
        for floor in 1...300 {
            let dims = Ladder.dimSteps(below: floor, count: 10)
            XCTAssertLessThanOrEqual(dims.count, 10)
            XCTAssertEqual(dims, Array(Set(dims)).sorted())
            XCTAssertTrue(dims.allSatisfy { $0 >= 2 && $0 < floor })
        }
    }
    func testStepsAndEnds() {
        let l = Ladder(floorStep: 13)
        XCTAssertEqual(l.moved(from: .off, by: -1), .off)
        XCTAssertEqual(l.moved(from: .off, by: 1), .dim(2))
        XCTAssertEqual(l.moved(from: .normal(1), by: 1), .normal(1))
        XCTAssertEqual(l.moved(from: .normal(Ladder.macMinimum), by: -1).isDim, true)
    }
    func testSavedLevelSurvivesAnotherLadder() {
        let small = Ladder(floorStep: 6)
        XCTAssertEqual(small.rungs[small.index(of: .dim(12))], .dim(5))
        let none = Ladder(floorStep: 13, dimAvailable: false)
        XCTAssertEqual(none.rungs[none.index(of: .dim(4))], .normal(Ladder.macMinimum))
    }
}

final class EngineTests: XCTestCase {
    func testReachesAndHoldsEveryDimLevel() {
        for rung in Ladder(floorStep: 58).rungs where rung.isDim {
            let rig = Rig()
            rig.run(1)
            rig.engine.select(rung, now: rig.now)
            rig.run(2)
            XCTAssertEqual(rig.engine.status, .holding)
            rig.engine.resetScore()
            rig.run(600)
            let s = rig.engine.score!
            XCTAssertGreaterThan(s.onTargetShare, 0.995, "\(rung) \(s)")
            XCTAssertLessThan(s.slipsPerMinute, 1, "\(rung) \(s)")
        }
    }
    /// The report from a real MacBook that led to 0.2.2 had 32 slips a minute.
    func testSteadyOnHardwareThatIsOff() {
        for (down, up) in [(1.0, 1.0), (1.2, 1.0), (1.0, 1.2), (0.8, 1.1), (1.3, 0.8)] {
            for (kick, latency) in [(0.0, 0.03), (0.05, 0.03), (0.0, 0.0), (0.03, 0.06)] {
                for step in [3, 9, 27, 57] {
                    var q = SimulatedKeyboard.Quirks(); q.downSpeed = down; q.upSpeed = up; q.kick = kick; q.latency = latency
                    let rig = Rig(quirks: q)
                    rig.run(1); rig.engine.select(.dim(step), now: rig.now); rig.run(90)
                    rig.engine.resetScore(); rig.run(300)
                    let s = rig.engine.score!
                    XCTAssertLessThan(s.slipsPerMinute, 3, "\(down) \(up) kick \(kick) latency \(latency) step \(step): \(s)")
                    XCTAssertGreaterThan(s.onTargetShare, 0.99, "\(down) \(up) \(kick) \(latency) \(step)")
                }
            }
        }
    }
    /// Slips high and low in turn once taught it that both ways were slow, which caused more of them.
    func testRecoversFromWronglyLearnedSpeeds() {
        for (down, up) in [(0.6, 0.6), (1.6, 1.6), (0.6, 1.5)] {
            var now = 100.0
            let keyboard = SimulatedKeyboard(clock: { now })
            let engine = BacklightEngine(port: keyboard, rung: .dim(9), method: .steady, floorStep: 58, rates: [9: DriftRates(down: down, up: up)])
            while now < 190 { now += max(engine.tick(now: now), 0.001) }
            engine.resetScore()
            while now < 490 { now += max(engine.tick(now: now), 0.001) }
            XCTAssertLessThan(engine.score!.slipsPerMinute, 1, "\(down) \(up)")
        }
    }
    func testSteadyBeatsTheOthers() {
        func slips(_ m: HoldMethod) -> Double {
            var q = SimulatedKeyboard.Quirks(); q.downSpeed = 1.15
            let rig = Rig(method: m, quirks: q)
            rig.run(1); rig.engine.select(.dim(9), now: rig.now); rig.run(60)
            rig.engine.resetScore(); rig.run(300)
            return rig.engine.score!.slipsPerMinute
        }
        XCTAssertLessThan(slips(.steady), slips(.timed))
        XCTAssertLessThan(slips(.steady), slips(.freeze))
    }
    /// From the same report: a darker level chosen while already fading down took 40 seconds to arrive.
    func testEveryChangeBetweenDimLevelsIsQuick() {
        let dims = Ladder(floorStep: 58).rungs.filter(\.isDim)
        for pause in [0.1, 1.0, 3.7] {
            let rig = Rig(); rig.run(1)
            for a in dims { for b in dims where a != b {
                rig.engine.select(a, now: rig.now); rig.run(1 + pause)
                rig.engine.select(b, now: rig.now); rig.run(1)
                guard case .dim(let s) = b else { continue }
                XCTAssertLessThanOrEqual(abs(rig.keyboard.step()! - s), 1, "\(a) to \(b)")
                XCTAssertEqual(rig.engine.status, .holding, "\(a) to \(b)")
            } }
        }
    }
    func testSleepTurnsTheLightOffWhileFadingDown() {
        for pause in [0.5, 2, 5, 9] {
            let rig = Rig(); rig.run(1); rig.engine.select(.dim(9), now: rig.now); rig.run(pause)
            rig.engine.sleep(now: rig.now); rig.run(1)
            rig.now += 1
            XCTAssertEqual(rig.keyboard.step(), 0)
        }
    }
    /// From a real report: the light took a minute to fade out after the screen slept.
    func testLightGoesOutWithTheScreenAsleep() {
        for (why, works) in [(SimulatedKeyboard.ScreenOff.needsAPause, true), (.ignoresMinimum, true), (.ignoresEverythingUp, false)] {
            for pause in stride(from: 2.0, to: 9, by: 0.7) {
                let rig = Rig(); rig.run(1); rig.engine.select(.dim(13), now: rig.now); rig.run(pause)
                rig.keyboard.screenOff = why
                let before = rig.keyboard.light
                rig.engine.sleep(now: rig.now)
                rig.run(6) { XCTAssertLessThan(rig.keyboard.light, before + 0.5, "never brighter") }
                rig.now += 1
                if works { XCTAssertLessThanOrEqual(rig.keyboard.step()!, 1, "\(why) \(pause)") }
                let sent = rig.keyboard.commands
                rig.run(120)
                XCTAssertEqual(rig.keyboard.commands, sent, "gives up quietly")
                rig.keyboard.screenOff = .no
                rig.engine.wake(now: rig.now); rig.run(4); check(rig, .dim(13))
            }
        }
    }
    func testWakingWhileTurningTheLightOff() {
        for after in stride(from: 0.1, to: 4, by: 0.13) {
            let rig = Rig(); rig.run(1); rig.engine.select(.dim(9), now: rig.now); rig.run(4)
            rig.keyboard.screenOff = .ignoresMinimum
            rig.engine.sleep(now: rig.now); rig.run(after)
            rig.keyboard.screenOff = .no
            rig.engine.wake(now: rig.now); rig.run(4); check(rig, .dim(9))
        }
    }
    func testChangingTheMethodAsleepKeepsItDark() {
        let rig = Rig(); rig.run(1); rig.engine.select(.dim(9), now: rig.now); rig.run(4)
        rig.engine.sleep(now: rig.now); rig.run(2)
        rig.engine.method = .freeze; rig.run(5)
        XCTAssertEqual(rig.engine.status, .asleep)
        XCTAssertEqual(rig.keyboard.step(), 0)
    }
    func testTwoWakeNoticesCountOnce() {
        let rig = Rig(); rig.run(1); rig.engine.select(.dim(9), now: rig.now); rig.run(3)
        rig.engine.sleep(now: rig.now); rig.run(5)
        rig.engine.wake(now: rig.now); rig.run(0.2)
        let before = rig.keyboard.reconnects
        rig.engine.wake(now: rig.now)
        XCTAssertEqual(rig.keyboard.reconnects, before)
        rig.run(3); check(rig, .dim(9))
    }
    func testLevelComesBackAfterSleep() {
        for rung in [Rung.dim(6), .normal(0.25), .off] {
            let rig = Rig()
            rig.run(1); rig.engine.select(rung, now: rig.now); rig.run(5)
            rig.engine.sleep(now: rig.now)
            rig.run(60)
            rig.keyboard.loseLight()
            rig.keyboard.refuseNext = 3          // not ready yet, as right after opening the lid
            rig.engine.wake(now: rig.now)
            rig.run(10)
            check(rig, rung)
        }
    }
    func testMacOSMovingTheLevelAfterWakeIsUndone() {
        let rig = Rig()
        rig.run(1); rig.engine.select(.dim(6), now: rig.now); rig.run(5)
        rig.engine.sleep(now: rig.now); rig.run(5)
        rig.engine.wake(now: rig.now); rig.run(2)
        rig.keyboard.setFromOutside(0.8)
        rig.run(5)
        check(rig, .dim(6))
    }
    func testKeyboardMissingForAWhile() {
        let rig = Rig()
        rig.run(1); rig.engine.select(.dim(6), now: rig.now); rig.run(3)
        rig.engine.sleep(now: rig.now)
        rig.keyboard.connected = false; rig.keyboard.loseLight()
        rig.engine.wake(now: rig.now)
        rig.run(60)
        guard case .failed = rig.engine.status else { return XCTFail("\(rig.engine.status)") }
        rig.keyboard.connected = true
        rig.run(20)
        check(rig, .dim(6))
    }
    func testRestoresTheSavedLevelAtLaunch() {
        for rung in [Rung.dim(3), .normal(0.125), .off] {
            let rig = Rig(level: 0.8, rung: rung)
            rig.run(5)
            check(rig, rung)
        }
    }
    func testFollowsControlCenter() {
        for from in [Rung.dim(6), .normal(0.25)] {
            let rig = Rig(); var adopted: Rung?
            rig.engine.onAdopt = { adopted = $0 }
            rig.run(1); rig.engine.select(from, now: rig.now); rig.run(20)
            rig.keyboard.setFromOutside(0.75)
            rig.run(8)
            XCTAssertEqual(adopted, .normal(0.75))
            XCTAssertEqual(rig.engine.rung, .normal(0.75))
        }
    }
    func testIdleTurnsOffAndBackOn() {
        let rig = Rig()
        rig.keyboard.idleTimeout = 30
        rig.run(1); rig.engine.select(.dim(6), now: rig.now); rig.run(5)
        XCTAssertTrue(rig.keyboard.idleSuspended)
        rig.keyboard.idleSeconds = 31
        rig.run(3)
        XCTAssertEqual(rig.engine.status, .idleOff)
        XCTAssertEqual(rig.keyboard.step(), 0)
        rig.keyboard.idleSeconds = 0
        rig.run(3)
        check(rig, .dim(6))
    }
    func testMacOSIdleDimIsNotTakenForAChoice() {
        let rig = Rig()
        rig.run(1); rig.engine.select(.normal(0.25), now: rig.now); rig.run(10)
        rig.keyboard.idleSeconds = 60
        rig.keyboard.setFromOutside(0)
        rig.run(20)
        XCTAssertEqual(rig.engine.rung, .normal(0.25))
    }
    func testBrightRoom() {
        let rig = Rig()
        rig.run(1); rig.engine.select(.dim(6), now: rig.now); rig.run(5)
        rig.keyboard.brightRoom = true
        rig.run(10)
        XCTAssertEqual(rig.engine.status, .suppressed)
        rig.keyboard.brightRoom = false
        rig.run(5)
        check(rig, .dim(6))
    }
    func testLearnsWhereTheMinimumIs() {
        for floor in [9, 15, 40] {
            var q = SimulatedKeyboard.Quirks(); q.floorStep = floor
            let rig = Rig(quirks: q)
            rig.run(1); rig.engine.select(.dim(6), now: rig.now); rig.run(8)
            XCTAssertEqual(rig.engine.ladder.floorStep, floor)
            XCTAssertEqual(rig.engine.status, .holding)
        }
    }
    func testNoStepMeansNormalLevelsOnly() {
        let k = SimulatedKeyboard(clock: { 0 }); k.stepReadable = false
        let e = BacklightEngine(port: k, rung: .dim(4), method: .steady, floorStep: nil, rates: [:])
        XCTAssertFalse(e.ladder.rungs.contains(where: \.isDim))
    }
    func testKeyHeldDownThroughEveryLevel() {
        let rig = Rig()
        rig.run(1)
        for delta in [-1, 1] {
            for _ in 0..<40 {
                rig.engine.select(rig.engine.ladder.moved(from: rig.engine.rung, by: delta), now: rig.now)
                rig.run(0.06)
            }
            rig.run(5)
            check(rig, delta < 0 ? .off : .normal(1))
        }
    }
    /// Hold up all the way, straight into holding down all the way, over and over, then tap at random.
    func testFastKeysEndWhereTheyShould() {
        for latency in [0.0, 0.03, 0.1] {
            var q = SimulatedKeyboard.Quirks(); q.latency = latency
            let rig = Rig(quirks: q); rig.run(1)
            func press(_ delta: Int, _ wait: Double) {
                rig.engine.select(rig.engine.ladder.moved(from: rig.engine.rung, by: delta), now: rig.now); rig.run(wait)
            }
            for _ in 0..<4 { for _ in 0..<35 { press(1, 0.09) }; for _ in 0..<35 { press(-1, 0.09) } }
            rig.run(1); check(rig, .off)
            var seed: UInt64 = 7
            func random(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
            for round in 0..<40 {
                for _ in 0..<random(30) + 1 { press(random(2) * 2 - 1, Double(random(12) + 1) / 100) }
                rig.run(1.5)
                let want = rig.engine.rung
                if case .dim(let s) = want { XCTAssertLessThanOrEqual(abs(rig.keyboard.step()! - s), 1, "round \(round) \(want)") } else { check(rig, want) }
            }
        }
    }
    /// The light keeps up with a held key instead of waiting for it to be let go.
    func testLightFollowsAHeldKey() {
        let rig = Rig(level: 1, rung: .normal(1)); rig.run(1)
        for _ in 0..<17 { rig.engine.select(rig.engine.ladder.moved(from: rig.engine.rung, by: -1), now: rig.now); rig.run(0.09) }
        rig.run(0.3)
        XCTAssertLessThan(rig.keyboard.step()!, 62)
    }
    func testChoosingWhileAsleepAppliesOnWake() {
        let rig = Rig()
        rig.run(1); rig.engine.sleep(now: rig.now)
        rig.engine.select(.dim(6), now: rig.now)
        XCTAssertEqual(rig.engine.status, .asleep)
        rig.engine.wake(now: rig.now); rig.run(5)
        check(rig, .dim(6))
    }
    func testAutoBrightnessOffAndReturned() {
        let rig = Rig(); rig.keyboard.autoBrightness = true
        rig.run(2)
        XCTAssertFalse(rig.keyboard.autoBrightness)
        rig.engine.release(restoreAuto: true)
        XCTAssertTrue(rig.keyboard.autoBrightness)
    }
    private func check(_ rig: Rig, _ rung: Rung, line: UInt = #line) {
        XCTAssertEqual(rig.engine.rung, rung, line: line)
        switch rung {
        case .off: XCTAssertEqual(rig.keyboard.step(), 0, line: line)
        case .dim(let s):
            XCTAssertEqual(rig.engine.status, .holding, line: line)
            XCTAssertEqual(rig.keyboard.step(), s, line: line)
        case .normal(let v): XCTAssertEqual(rig.keyboard.level()!, v, accuracy: 0.001, line: line)
        }
    }
}

final class TunerTests: XCTestCase {
    func testStartingToMeasureCausesNoSlip() {
        let rig = Rig(); rig.run(1); rig.engine.select(.dim(13), now: rig.now); rig.run(3)
        rig.engine.resetScore(); rig.run(20)
        XCTAssertEqual(rig.engine.score?.slips, 0)
        XCTAssertEqual(rig.engine.score!.seconds, 20, accuracy: 0.2)
    }
    func testNobodyTypingDoesNotStopTuning() {
        let rig = Rig(); rig.keyboard.idleTimeout = 5; rig.keyboard.idleSeconds = 60; rig.run(1)
        let tuner = Tuner(engine: rig.engine)!
        rig.run(tuner.seconds + 10) { tuner.tick(now: rig.now) }
        XCTAssertEqual(tuner.results?.count, 3)
        XCTAssertFalse(rig.engine.ignoresIdle)
    }
    private func tune(_ q: SimulatedKeyboard.Quirks) -> (Rig, Tuner) {
        let rig = Rig(quirks: q)
        rig.run(1); rig.engine.select(.dim(9), now: rig.now); rig.run(3)
        let tuner = Tuner(engine: rig.engine)!
        rig.run(tuner.seconds + 90) { tuner.tick(now: rig.now) }
        return (rig, tuner)
    }
    func testRestoresTheLevelAndRanksAll() {
        let (rig, tuner) = tune(.init())
        XCTAssertEqual(tuner.results?.count, 3)
        XCTAssertEqual(rig.engine.rung, .dim(9))
        XCTAssertEqual(rig.engine.method, tuner.results?.first?.method)
    }
    func testDoesNotPickTheFixedBeatOnUnevenHardware() {
        var q = SimulatedKeyboard.Quirks(); q.downSpeed = 1.2
        XCTAssertNotEqual(tune(q).1.results?.first?.method, .timed)
    }
}

final class HeldKeyTests: XCTestCase {
    func testOverlappingFingers() {
        var k = HeldKey()
        k.press(1); k.press(2)
        XCTAssertFalse(k.release(1)); XCTAssertEqual(k.id, 2)
        XCTAssertTrue(k.release(2)); XCTAssertFalse(k.release(2))
    }
}

final class KeyMapTests: XCTestCase {
    let sample = """
    RegistryID  Key                   Value
    100000a5c   UserKeyMapping   (
            {
            HIDKeyboardModifierMappingDst = 30064771113;
            HIDKeyboardModifierMappingSrc = 30064771129;
        }
    )
    """
    func testParse() {
        XCTAssertEqual(KeyMap.parse(sample), [KeyMapping(0x700000039, 0x700000029)])
        XCTAssertEqual(KeyMap.parse("RegistryID  Key Value\n100000a5c UserKeyMapping (null)\n"), [])
        XCTAssertEqual(KeyMap.parse("(\n)\n"), [])
        XCTAssertEqual(KeyMap.parse(""), [])
        XCTAssertNil(KeyMap.parse("( { Something = 3; } )"))
    }
    func testSeveralServices() {
        XCTAssertEqual(KeyMap.parse("RegistryID Key Value\n1 UserKeyMapping (null)\n" + sample + "\n" + sample + "\n3 UserKeyMapping (null)"), [KeyMapping(0x700000039, 0x700000029)])
        XCTAssertEqual(KeyMap.parse("1 UserKeyMapping (null)\n2 UserKeyMapping (null)"), [])
    }
    func testAddAndRemoveLeavesOthersAlone() {
        let caps = KeyMapping(0x700000039, 0x700000029), light = KeyMapping(KeyMap.dictation, 0xFF00000009)
        let (new, displaced) = KeyMap.adding(to: [caps, light])
        XCTAssertEqual(new, [caps] + KeyMap.ours)
        XCTAssertEqual(displaced, [light])
        XCTAssertEqual(KeyMap.adding(to: new).new, new)
        XCTAssertEqual(KeyMap.adding(to: new).displaced, [])
        XCTAssertEqual(KeyMap.removing(from: new, restoring: displaced), [caps, light])
    }
    func testJSON() throws {
        let object = try JSONSerialization.jsonObject(with: Data(KeyMap.json(KeyMap.ours).utf8)) as? [String: [[String: NSNumber]]]
        XCTAssertEqual(object?["UserKeyMapping"]?.first?["HIDKeyboardModifierMappingSrc"]?.uint64Value, KeyMap.dictation)
    }
}

final class StorageTests: XCTestCase {
    private func temp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("settings.json") }
    func testRoundTrip() throws {
        var p = Preferences()
        p.rung = .dim(4); p.rates = [4: .init(down: 0.1, up: 0.2)]; p.shortcuts = [.toggle: .init(keyCode: 3, modifiers: 256, label: "⌘F")]
        p.autoWasOn = true; p.tuning = [.init(method: .freeze, slipsPerMinute: 1, onTargetPercent: 99, commandsPerMinute: 2)]
        let url = temp()
        try p.save(to: url)
        XCTAssertEqual(Preferences.load(from: url), p)
    }
    func testSettingsFromBeforeNewsShowIt() throws {
        let url = temp()
        try Preferences().save(to: url)
        try #"{"hasRunBefore":true}"#.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertLessThan(Preferences.load(from: url).newsSeen, Preferences.latestNews)
    }
    func testDamagedFileKeepsWhatItCan() throws {
        let url = temp()
        try Preferences().save(to: url)
        try #"{"rung":{"dim":{"_0":4}},"method":"from the future","showOverlay":false}"#.write(to: url, atomically: true, encoding: .utf8)
        let p = Preferences.load(from: url)
        XCTAssertEqual(p.rung, .dim(4)); XCTAssertEqual(p.method, .steady); XCTAssertFalse(p.showOverlay)
        try "nonsense".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(Preferences.load(from: url), Preferences())
    }
    func testTraceLeavesPersonalThingsOut() {
        let t = Trace(file: nil)
        t.add("file", "/Users/sam/Library/x from sam@example.com at 192.168.1.20")
        let line = t.recent()[0]
        for secret in ["sam", "example.com", "192.168"] { XCTAssertFalse(line.contains(secret)) }
    }
    func testTraceFileIsKeptAndBounded() throws {
        let url = temp().deletingLastPathComponent().appendingPathComponent("trace.log")
        let t = Trace(file: url)
        for _ in 0..<900 { t.add("test", String(repeating: "x", count: 60_000)) }
        t.flush()
        let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as! Int
        XCTAssertLessThan(size, Trace.maxBytes + 200_000)
        XCTAssertFalse(Trace(file: url).recent().isEmpty)
        t.detail("test", "only in debug mode")
        XCTAssertFalse(t.recent().last!.contains("only in debug"))
    }
    func testReportNamesTheCause() {
        let rig = Rig()
        rig.run(1); rig.keyboard.connected = false
        rig.engine.select(.dim(4), now: rig.now); rig.run(5)
        var f = Facts(); f.status = rig.engine.status; f.stepReadable = true; f.functionKeysWorking = true; f.startsAtLogin = true
        let text = Report.markdown(f, preferences: Preferences(), trace: [])
        XCTAssertTrue(text.contains("Keyboard backlight | Problem"))
        XCTAssertTrue(text.contains("Light level | Problem"))
    }
}

final class UpdateTests: XCTestCase {
    func testNewer() {
        for (a, b) in [("0.2.1", "0.2.0"), ("0.10.0", "0.9.3"), ("1.0", "0.9.9"), ("1.0.1", "1.0")] {
            XCTAssertTrue(Release.isNewer(a, than: b)); XCTAssertFalse(Release.isNewer(b, than: a))
        }
        for (a, b) in [("1.0", "1.0.0"), ("nonsense", "0.1.0"), ("1.0", "dev"), ("", "0.1.0")] { XCTAssertFalse(Release.isNewer(a, than: b)) }
    }
    func testReadsGitHubsAnswer() throws {
        let r = try Release(json: Data(#"{"tag_name":"v0.3.0","assets":[{"name":"NiteCap.pkg","browser_download_url":"https://e.test/p"},{"name":"NiteCap-0.3.0-mac.zip","browser_download_url":"https://e.test/z"}]}"#.utf8))
        XCTAssertEqual(r, Release(version: "0.3.0", zip: URL(string: "https://e.test/z")))
        XCTAssertNil(try Release(json: Data(#"{"tag_name":"v0.3.0","assets":[]}"#.utf8)).zip)
        XCTAssertThrowsError(try Release(json: Data("<html>".utf8)))
    }
    func testSwapReplacesOrLeavesTheOldOne() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("it's a \(UUID().uuidString)")
        let target = root.appendingPathComponent("Apps/NiteCap.app"), new = root.appendingPathComponent("work/new/NiteCap.app"), work = root.appendingPathComponent("work")
        try fm.createDirectory(at: target, withIntermediateDirectories: true); try fm.createDirectory(at: new, withIntermediateDirectories: true)
        try "old".write(to: target.appendingPathComponent("v"), atomically: true, encoding: .utf8)
        try "new".write(to: new.appendingPathComponent("v"), atomically: true, encoding: .utf8)
        let script = work.appendingPathComponent("swap.sh")
        try UpdateScripts.swap.write(to: script, atomically: true, encoding: .utf8)
        func swap() throws -> Int32 {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [script.path, new.path, target.path, work.path]; try p.run(); p.waitUntilExit(); return p.terminationStatus
        }
        XCTAssertEqual(try swap(), 0)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("v"), encoding: .utf8), "new")
        XCTAssertNotEqual(try swap(), 0)      // nothing to install any more
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("v"), encoding: .utf8), "new")
    }
}

final class SpellingTests: XCTestCase {
    func testUSEnglish() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        // Split so this list doesn't catch itself.
        let british = ["colo" + "ur", "gr" + "ey", "cent" + "re", "favou" + "rite", "behavio" + "ur", "licen" + "ce", "organi" + "se", "recogni" + "se", "dimm" + "able ty" + "re"]
        for folder in ["Sources", "Tests", "docs", "pkg", "."] {
            let base = root.appendingPathComponent(folder)
            let files = folder == "." ? (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
                : (FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
            for file in files where ["swift", "md", "html", "xml", "m", "h"].contains(file.pathExtension) {
                let text = try String(contentsOf: file, encoding: .utf8).lowercased()
                for word in british { XCTAssertFalse(text.contains(word), "\(word) in \(file.lastPathComponent)") }
            }
        }
    }
}
