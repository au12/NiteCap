import CoreGraphics
import Foundation
import KeyboardBridge
import NiteCapCore

/// The real keyboard.
final class MacKeyboard: BacklightPort {
    private let bridge = NCKeyboard()
    private var timeout = 0.0
    private var timeoutRead = -Double.infinity

    func reconnect() -> Bool { bridge.reconnect() }
    func set(_ value: Float, fadeMs: Int) -> Bool { bridge.setBrightness(value, fadeMilliseconds: Int32(clamping: fadeMs)) }
    func level() -> Float? { let v = bridge.brightness(); return v < 0 ? nil : v }
    func step() -> Int? { let s = bridge.hardwareStep(); return s < 0 ? nil : s }
    var isSuppressed: Bool { bridge.suppressed }
    var isIdleDimmed: Bool { bridge.idleDimmed }
    var autoBrightness: Bool {
        get { bridge.autoBrightness }
        set { bridge.autoBrightness = newValue }
    }
    func suspendIdleDimming(_ on: Bool) { bridge.suspendIdleDimming(on) }

    /// Asked many times a second while holding, and it only changes in System Settings.
    var idleTimeout: Double {
        let now = ProcessInfo.processInfo.systemUptime
        if now - timeoutRead > 5 { timeout = bridge.idleTimeout; timeoutRead = now }
        return timeout
    }
    var idleSeconds: Double {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }
    var connected: Bool { bridge.connected }
    var summary: String { bridge.hardwareSummary() }
}
