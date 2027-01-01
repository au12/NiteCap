import Foundation

public struct Check: Equatable, Sendable {
    public enum Verdict: String, Sendable { case good = "OK", warning = "Look", bad = "Problem" }
    public var title: String
    public var verdict: Verdict
    public var detail: String
    public init(_ title: String, _ verdict: Verdict, _ detail: String) { self.title = title; self.verdict = verdict; self.detail = detail }
}

/// The facts "Check everything" and the report are made from.
public struct Facts: Sendable {
    public var appVersion = ""
    public var macOS = ""
    public var model = ""
    public var keyboardFound = false
    public var stepReadable = false
    public var level: Float?
    public var step: Int?
    public var status: EngineStatus = .starting
    public var rungName = ""
    public var wantsDim = false
    public var functionKeysOn = true
    public var functionKeysWorking = false
    public var startsAtLogin = false
    public var unavailableShortcuts: [String] = []
    public var settingsSaved = true
    public var newerVersion: String?
    public var score: HoldScore?
    public var bridge = ""
    /// What hidutil says about key changes, when F5 and F6 aren't working.
    public var keys = ""
    public init() {}
}

public enum Report {
    public static func checks(_ f: Facts) -> [Check] {
        var out: [Check] = []
        out.append(f.keyboardFound
            ? Check("Keyboard backlight", .good, "Found the built-in keyboard.")
            : Check("Keyboard backlight", .bad, "macOS doesn't list a built-in backlit keyboard. With the lid closed it can go missing until you open it."))
        out.append(f.stepReadable
            ? Check("Extra-dim levels", .good, "The hardware step can be read (now \(f.step.map(String.init) ?? "?")).")
            : Check("Extra-dim levels", .bad, "This Mac doesn't report the hardware step, so only the normal levels work."))
        switch f.status {
        case .failed(let why): out.append(Check("Light level", .bad, "\(why). NiteCap keeps trying."))
        case .suppressed: out.append(Check("Light level", .warning, "macOS has the backlight off because the room is bright."))
        case .asleep, .idleOff: out.append(Check("Light level", .good, "Off for now; \(f.rungName) comes back when you do."))
        default: out.append(Check("Light level", .good, "Set to \(f.rungName)."))
        }
        if let s = f.score, f.wantsDim, s.seconds > 20 {
            out.append(s.slipsPerMinute > 4
                ? Check("Steadiness", .warning, String(format: "The light slips %.1f times a minute. Run Tune for this Mac.", s.slipsPerMinute))
                : Check("Steadiness", .good, String(format: "%.1f slips a minute.", s.slipsPerMinute)))
        }
        if f.functionKeysOn {
            out.append(f.functionKeysWorking
                ? Check("F5 and F6", .good, "They dim and brighten the keyboard.")
                : Check("F5 and F6", .bad, "macOS didn't accept the key change. Turn the switch off and on again under Keys."))
        } else {
            out.append(Check("F5 and F6", .good, "Left as macOS has them."))
        }
        if !f.unavailableShortcuts.isEmpty {
            out.append(Check("Shortcuts", .warning, "Another app already uses \(f.unavailableShortcuts.joined(separator: ", "))."))
        }
        out.append(f.startsAtLogin
            ? Check("Opens at login", .good, "Your level comes back after a restart.")
            : Check("Opens at login", .warning, "Off, so your level won't come back after a restart until you open NiteCap."))
        out.append(f.settingsSaved
            ? Check("Settings file", .good, "Saved.")
            : Check("Settings file", .bad, "Couldn't be written, so your level won't be remembered."))
        if let v = f.newerVersion { out.append(Check("Version", .warning, "NiteCap \(v) is out. Update it in Settings.")) }
        return out
    }

    public static func markdown(_ f: Facts, preferences p: Preferences, trace: [String], now: Date = Date()) -> String {
        let checks = self.checks(f)
        let bad = checks.filter { $0.verdict != .good }
        var s = "# NiteCap report\n\n"
        s += bad.isEmpty ? "**Everything checks out.**\n\n"
            : "**\(bad.count) thing\(bad.count == 1 ? "" : "s") to look at:** " + bad.map(\.title).joined(separator: ", ") + "\n\n"
        s += "| Check | Result | Detail |\n|---|---|---|\n"
        for c in checks { s += "| \(c.title) | \(c.verdict.rawValue) | \(c.detail) |\n" }
        s += "\n## This Mac\n\n"
        s += "- NiteCap \(f.appVersion), macOS \(f.macOS), \(f.model)\n"
        s += "- Level \(f.rungName), macOS says \(f.level.map { "\($0)" } ?? "?"), hardware step \(f.step.map(String.init) ?? "?")\n"
        s += "- macOS minimum at step \(p.floorStep.map(String.init) ?? "not measured yet"), hold method \(p.method.title)\n"
        if let score = f.score {
            s += String(format: "- This hold: %.0f s, %.1f%% on the step, %d slips, %d commands\n", score.seconds, score.onTargetShare * 100, score.slips, score.commands)
        }
        for (step, r) in p.rates.sorted(by: { $0.key < $1.key }) {
            s += String(format: "- Speed at step %d, against a straight fade: down x%.2f, up x%.2f\n", step, r.down, r.up)
        }
        for t in p.tuning ?? [] {
            s += String(format: "- Tuning, %@: %.1f slips/min, %.1f%% on the step, %.0f commands/min\n", t.method.title, t.slipsPerMinute, t.onTargetPercent, t.commandsPerMinute)
        }
        if !f.bridge.isEmpty { s += "\n## Backlight hardware\n\n```\n\(Trace.scrubLines(f.bridge))\n```\n" }
        if !f.keys.isEmpty { s += "\n## Key changes\n\n```\n\(Trace.scrubLines(f.keys))\n```\n" }
        let trouble = trace.filter { $0.contains(" error ") || $0.contains(" crash ") }.suffix(20)
        if !trouble.isEmpty { s += "\n## Newest trouble\n\n```\n\(trouble.joined(separator: "\n"))\n```\n" }
        s += "\n## Timeline\n\n```\n\(trace.suffix(3000).joined(separator: "\n"))\n```\n"
        return s
    }
}

extension Trace {
    static func scrubLines(_ text: String) -> String { text.split(separator: "\n").map { scrub(String($0)) }.joined(separator: "\n") }
}
