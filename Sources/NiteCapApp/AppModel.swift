import AppKit
import NiteCapCore
import ServiceManagement
import SwiftUI

enum BuildInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    static let repo = URL(string: "https://github.com/au12/NiteCap")!
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel(demo: CommandLine.arguments.contains("--demo"))

    @Published private(set) var state = Snapshot()
    @Published private(set) var preferences: Preferences
    @Published private(set) var functionKeysWorking = false
    @Published private(set) var refusedShortcuts: [String] = []
    @Published private(set) var startsAtLogin = false
    @Published private(set) var loginNeedsApproval = false
    @Published private(set) var tuningNote: String?
    @Published private(set) var settingsSaved = true
    @Published var toast: String?
    /// True once a shortcut has arrived.
    @Published private(set) var heardFunctionKey = false

    let demo: Bool
    let trace: Trace
    let updater: Updater
    /// How the last update went, for the first look after it.
    @Published private(set) var updateResult: String?
    private var updateTimer: Timer?
    private let host: EngineHost
    private let hotKeys = HotKeys()
    let overlay = Overlay()
    private var observers: [NSObjectProtocol] = []
    private var saveSoon: DispatchWorkItem?
    private var started = false
    private var activity: NSObjectProtocol?
    private var screenOn: NSObjectProtocol?
    private var awakePrecisely = false

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NiteCap")
    private static let settingsFile = folder.appendingPathComponent("settings.json")
    private static let traceFile = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/NiteCap/trace.log")
    private static let runningFile = folder.appendingPathComponent("running")

    init(demo: Bool) {
        self.demo = demo
        trace = Trace(file: demo ? nil : Self.traceFile)
        var p = demo ? Preferences() : Preferences.load(from: Self.settingsFile)
        let port: BacklightPort
        if demo {
            p.rung = .dim(6)
            p.hasRunBefore = true
            p.newsSeen = Preferences.latestNews
            p.floorStep = Ladder.defaultFloorStep
            port = SimulatedKeyboard(clock: { ProcessInfo.processInfo.systemUptime }, level: 0.4)
        } else {
            let keyboard = MacKeyboard()
            if keyboard.autoBrightness { p.autoWasOn = true }
            // The first time, start from wherever the keyboard already is.
            if !p.hasRunBefore, let level = keyboard.level() {
                p.rung = Ladder(floorStep: Ladder.defaultFloorStep).nearestNormal(to: level)
                if p.rung != .off { p.lastLit = p.rung }
            }
            port = keyboard
        }
        preferences = p
        trace.isDebug = p.debugOn
        let trace = self.trace
        updater = Updater { trace.add($0, $1) }
        host = EngineHost(port: port, preferences: p, trace: trace)
        state = host.current
    }

    // MARK: Life cycle

    func start() {
        guard !started else { return }
        started = true
        trace.add("app", "NiteCap \(BuildInfo.version) started on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        host.onChange = { [weak self] s in MainActor.assumeIsolated { self?.changed(s) } }
        host.onAdopt = { [weak self] rung in MainActor.assumeIsolated { self?.remember(rung) } }
        host.onTuned = { [weak self] results, trouble in MainActor.assumeIsolated { self?.tuned(results, trouble) } }
        hotKeys.onAction = { [weak self] action in self?.perform(action, fromKey: true) }
        if !demo {
            if FileManager.default.fileExists(atPath: Self.runningFile.path) { trace.add("crash", "the last run didn't end properly") }
            save()
            try? Data().write(to: Self.runningFile)
            hotKeys.install()
            applyKeys()
            if !preferences.hasRunBefore {
                preferences.hasRunBefore = true
                preferences.newsSeen = Preferences.latestNews
                setStartsAtLogin(true, quietly: true)
                save()
            }
            refreshLogin()
        } else {
            functionKeysWorking = true
            startsAtLogin = true
        }
        stayAwake(precisely: false)
        observePower()
        host.start()
        if !demo { startUpdates() }
    }

    private func startUpdates() {
        if let from = preferences.updatingFrom {
            preferences.updatingFrom = nil
            save()
            updateResult = from == BuildInfo.version ? "The update wasn't installed. You still have version \(from)." : "Updated to version \(BuildInfo.version)."
            trace.add(from == BuildInfo.version ? "error" : "update", updateResult ?? "")
        }
        updater.beforeQuit = { [weak self] in
            self?.preferences.updatingFrom = BuildInfo.version
            self?.save()
        }
        if CommandLine.arguments.contains("--update") { updater.check(thenInstall: true); return }
        let daily: @MainActor () -> Void = { [weak self] in
            guard let self, self.preferences.checkForUpdates, self.updater.available == nil else { return }
            self.updater.check(quietly: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { MainActor.assumeIsolated { daily() } }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { _ in MainActor.assumeIsolated { daily() } }
    }

    func setCheckForUpdates(_ on: Bool) { preferences.checkForUpdates = on; save(); say("Saved") }

    private func observePower() {
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ work: @escaping @MainActor () -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { work() } })
        }
        on(NSWorkspace.willSleepNotification) { [weak self] in self?.save(); self?.host.sleep() }
        on(NSWorkspace.screensDidSleepNotification) { [weak self] in self?.host.sleep() }
        on(NSWorkspace.didWakeNotification) { [weak self] in self?.woke(needsScreen: true) }
        on(NSWorkspace.screensDidWakeNotification) { [weak self] in self?.woke(needsScreen: false) }
        on(NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in self?.woke(needsScreen: true) }
        on(NSWorkspace.sessionDidResignActiveNotification) { [weak self] in self?.host.sleep() }
    }

    private func woke(needsScreen: Bool) {
        // A dark wake, for backups and mail, shouldn't light the keys.
        if needsScreen, CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return }
        host.wake()
        if preferences.functionKeys, !demo { applyKeys() }
    }

    func quit() { NSApp.terminate(nil) }

    func willQuit() {
        guard started, !demo else { return }
        host.release(restoreAuto: preferences.autoWasOn)
        if preferences.functionKeys { KeyRemapper.turnOff(restoring: preferences.displacedMappings) }
        preferences.displacedMappings = []
        preferences.autoWasOn = false
        save()
        trace.add("app", "quit")
        trace.flush()
        try? FileManager.default.removeItem(at: Self.runningFile)
    }

    // MARK: What's new

    var hasNews: Bool { preferences.newsSeen < Preferences.latestNews }
    func closeNews() { preferences.newsSeen = Preferences.latestNews; save() }
    func demoNews() { if demo { preferences.newsSeen = 0 } }

    // MARK: Level

    var ladder: Ladder { state.ladder }
    var index: Int { ladder.index(of: preferences.rung) }
    var levelName: String { ladder.name(preferences.rung) }

    func select(_ rung: Rung) {
        guard rung != preferences.rung else { return }
        remember(rung)
        host.select(rung)
    }

    private func remember(_ rung: Rung) {
        preferences.rung = rung
        if rung != .off { preferences.lastLit = rung }
        saveShortly()
    }

    func perform(_ action: ShortcutAction, fromKey: Bool = false) {
        if fromKey { heardFunctionKey = true }
        switch action {
        case .dimmer: select(ladder.moved(from: preferences.rung, by: -1))
        case .brighter: select(ladder.moved(from: preferences.rung, by: 1))
        case .toggle: select(preferences.rung == .off ? preferences.lastLit : .off)
        }
        if fromKey, preferences.showOverlay { overlay.show(fraction: Double(index) / Double(ladder.rungs.count - 1), name: levelName) }
    }

    private func changed(_ s: Snapshot) {
        state = s
        stayAwake(precisely: s.rung.isDim && s.status != .asleep)
        keepScreenOn(s.tuning != nil)
        var p = preferences
        p.rates = s.rates
        if s.ladder.floorStep != (p.floorStep ?? Ladder.defaultFloorStep) { p.floorStep = s.ladder.floorStep }
        if p != preferences { preferences = p; saveShortly() }
    }

    /// Without this, macOS slows down an app with no window ("App Nap"), and with it the keys and the hold.
    /// It doesn't keep the Mac awake.
    private func stayAwake(precisely: Bool) {
        guard precisely != awakePrecisely || activity == nil else { return }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        awakePrecisely = precisely
        activity = ProcessInfo.processInfo.beginActivity(
            options: precisely ? [.userInitiatedAllowingIdleSystemSleep, .latencyCritical] : .userInitiatedAllowingIdleSystemSleep,
            reason: "Keyboard backlight")
    }

    /// Tuning takes over two minutes without a touch, and a sleeping screen takes the keyboard's light with it.
    private func keepScreenOn(_ on: Bool) {
        if on, screenOn == nil {
            screenOn = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Tuning the keyboard backlight")
        } else if !on, let activity = screenOn {
            ProcessInfo.processInfo.endActivity(activity)
            screenOn = nil
        }
    }

    func demoOverlay() -> Int {
        overlay.show(fraction: Double(index) / Double(ladder.rungs.count - 1), name: levelName, stay: true)
        return overlay.windowNumber
    }

    var statusLine: String {
        if let t = state.tuning { return "Tuning, \(Int(t * 100))% done" }
        switch state.status {
        case .starting: return "Starting"
        case .moving: return "Fading"
        case .normal: return "Held by macOS"
        case .holding: return "Held by NiteCap"
        case .asleep: return "Asleep"
        case .idleOff: return "Off until you type"
        case .suppressed: return "Off: the room is bright"
        case .failed(let why): return why
        }
    }
    var statusColor: Color {
        switch state.status {
        case .normal, .holding: return .green
        case .failed: return .red
        case .suppressed: return .orange
        default: return .gray
        }
    }

    // MARK: Tuning

    func setMethod(_ m: HoldMethod) { preferences.method = m; host.setMethod(m); save(); say("Saved") }
    func tune() { tuningNote = nil; host.tune() }
    func cancelTuning() { host.cancelTuning() }
    private func tuned(_ results: [Tuner.Result]?, _ trouble: String?) {
        if let results, let best = results.first {
            preferences.tuning = results
            preferences.method = best.method
            save()
            tuningNote = "\(best.method.title) was the steadiest on this Mac, so it's now in use."
        } else {
            tuningNote = trouble
        }
    }

    // MARK: Keys

    func setFunctionKeys(_ on: Bool) {
        preferences.functionKeys = on
        if !demo {
            if !on {
                KeyRemapper.turnOff(restoring: preferences.displacedMappings)
                preferences.displacedMappings = []
            }
            applyKeys()
        }
        save()
        say(on ? "F5 and F6 control the backlight" : "F5 and F6 are back to normal")
    }

    private func applyKeys() {
        if preferences.functionKeys {
            if let displaced = KeyRemapper.turnOn() {
                if !displaced.isEmpty { preferences.displacedMappings = displaced; save() }
                functionKeysWorking = true
            } else {
                functionKeysWorking = false
                trace.add("error", "hidutil didn't accept the key change")
            }
        } else {
            functionKeysWorking = false
        }
        refusedShortcuts = hotKeys.register(functionKeys: preferences.functionKeys, custom: preferences.shortcuts)
        if !refusedShortcuts.isEmpty { trace.add("error", "shortcuts refused: \(refusedShortcuts.joined(separator: " "))") }
    }

    func setShortcut(_ s: Shortcut?, for action: ShortcutAction) {
        for (other, existing) in preferences.shortcuts where other != action && existing == s { preferences.shortcuts[other] = nil }
        preferences.shortcuts[action] = s
        if !demo { applyKeys() }
        save()
        say("Saved")
    }

    /// Shortcuts are off while a new one is being typed, or the old one would fire.
    func pauseShortcuts(_ pause: Bool) {
        guard !demo else { return }
        if pause { _ = hotKeys.register(functionKeys: false, custom: [:]) } else { applyKeys() }
    }

    func setOverlay(_ on: Bool) { preferences.showOverlay = on; save(); say("Saved") }

    // MARK: Login

    func refreshLogin() {
        guard !demo else { return }
        let status = SMAppService.mainApp.status
        startsAtLogin = status == .enabled
        loginNeedsApproval = status == .requiresApproval
    }

    func setStartsAtLogin(_ on: Bool, quietly: Bool = false) {
        guard !demo else { startsAtLogin = on; return }
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
        catch { trace.add("error", "login item: \(error.localizedDescription)") }
        refreshLogin()
        if loginNeedsApproval, !quietly { SMAppService.openSystemSettingsLoginItems() }
        if !quietly { say(startsAtLogin ? "Opens at login" : on ? "Allow NiteCap in System Settings" : "Won't open at login") }
    }

    // MARK: Help

    func setDebug(_ on: Bool) {
        preferences.debugUntil = on ? Date().addingTimeInterval(7 * 86400) : nil
        trace.isDebug = on
        trace.add("app", "debug mode \(on ? "on" : "off")")
        save()
    }

    func facts() -> Facts {
        refreshLogin()
        var f = host.facts()
        f.appVersion = BuildInfo.version
        let v = ProcessInfo.processInfo.operatingSystemVersion
        f.macOS = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        f.model = Self.model
        f.functionKeysOn = preferences.functionKeys
        if !demo, preferences.functionKeys { functionKeysWorking = KeyRemapper.isOn() }
        f.functionKeysWorking = functionKeysWorking
        if f.functionKeysOn, !f.functionKeysWorking, !demo { f.keys = KeyRemapper.raw() }
        f.startsAtLogin = startsAtLogin
        f.unavailableShortcuts = refusedShortcuts
        f.settingsSaved = settingsSaved
        f.newerVersion = updater.available?.version
        return f
    }

    private static let model: String = {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var name = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &name, &size, nil, 0)
        return String(cString: name)
    }()

    func markMoment() { trace.add("mark", "something just went wrong here"); say("Marked") }

    func saveReport() {
        let text = Report.markdown(facts(), preferences: preferences, trace: trace.recent())
        let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withDashSeparatorInDate])
        let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appendingPathComponent("nitecap-report-\(day).md")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            say("Saved to Downloads")
        } catch {
            say("Couldn't write to Downloads")
        }
    }

    func clearTrace() { trace.clear(); say("Deleted") }

    // MARK: Storage

    private func saveShortly() {
        saveSoon?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.save() } }
        saveSoon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func save() {
        saveSoon?.cancel()
        guard !demo else { return }
        do { try preferences.save(to: Self.settingsFile); settingsSaved = true }
        catch { settingsSaved = false; trace.add("error", "settings weren't saved: \(error.localizedDescription)") }
    }

    private func say(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in if self?.toast == text { self?.toast = nil } }
    }
}
