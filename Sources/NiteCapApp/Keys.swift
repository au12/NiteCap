import AppKit
import Carbon.HIToolbox
import NiteCapCore

/// Turns F5 and F6 on the MacBook's own keyboard into keys only NiteCap listens to, with Apple's `hidutil`.
enum KeyRemapper {
    private static func hidutil(_ arguments: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = ["property", "--matching", KeyMap.matching] + arguments
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    /// What `hidutil` prints, for the report when something is wrong.
    static func raw() -> String { hidutil(["--get", "UserKeyMapping"]) ?? "hidutil didn't answer" }
    static func current() -> [KeyMapping]? { hidutil(["--get", "UserKeyMapping"]).flatMap(KeyMap.parse) }

    private static func set(_ mappings: [KeyMapping]) -> Bool { hidutil(["--set", KeyMap.json(mappings)]) != nil }

    /// Returns the swaps ours stand in for, or nil when it didn't work.
    static func turnOn() -> [KeyMapping]? {
        // Not being able to read what's there is no reason to overwrite it.
        guard let now = current() else { return nil }
        let (new, displaced) = KeyMap.adding(to: now)
        if new == now { return [] }
        return set(new) ? displaced : nil
    }

    static func turnOff(restoring displaced: [KeyMapping]) {
        guard let now = current(), now.contains(where: KeyMap.ours.contains) else { return }
        _ = set(KeyMap.removing(from: now, restoring: displaced))
    }

    static func isOn() -> Bool { current().map { Set(KeyMap.ours).isSubset(of: $0) } ?? false }
}

/// System-wide shortcuts. Carbon's, because they need no Accessibility permission.
@MainActor
final class HotKeys {
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: ShortcutAction] = [:]
    private var handler: EventHandlerRef?
    private var repeater: Timer?
    private var held = HeldKey()
    private var nextID: UInt32 = 1
    var onAction: (ShortcutAction) -> Void = { _ in }

    func install() {
        var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return noErr }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let number = id.id
            let me = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { me.handle(number, pressed: pressed) }
            return noErr
        }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func handle(_ id: UInt32, pressed: Bool) {
        guard pressed else {
            if held.release(id) { stopRepeating() }
            return
        }
        guard let action = actions[id] else { return }
        stopRepeating()
        held.press(id)
        onAction(action)
        guard action != .toggle else { return }
        // Held down, it keeps going, like the old keys.
        let first = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.startRepeating(action) }
        }
        RunLoop.main.add(first, forMode: .common)
        repeater = first
    }

    private func stopRepeating() {
        repeater?.invalidate()
        repeater = nil
    }

    private func startRepeating(_ action: ShortcutAction) {
        let timer = Timer(timeInterval: 0.09, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.onAction(action) }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeater = timer
    }

    /// Replaces every shortcut. Returns the labels macOS refused, usually because another app has them.
    func register(functionKeys: Bool, custom: [ShortcutAction: Shortcut]) -> [String] {
        stopRepeating()
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs = [:]; actions = [:]
        var refused: [String] = []
        if functionKeys {
            if !add(UInt32(kVK_F18), 0, .dimmer) { refused.append("F5") }
            if !add(UInt32(kVK_F19), 0, .brighter) { refused.append("F6") }
            if !add(UInt32(kVK_F18), UInt32(shiftKey), .toggle) { refused.append("⇧F5") }
        }
        for (action, s) in custom where !add(s.keyCode, s.modifiers, action) { refused.append(s.label) }
        return refused
    }

    private func add(_ key: UInt32, _ modifiers: UInt32, _ action: ShortcutAction) -> Bool {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(key, modifiers, EventHotKeyID(signature: 0x4E43_4150, id: id), GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs[id] = ref
        actions[id] = action
        return true
    }
}

extension Shortcut {
    /// From a key press in the settings. Nil when it has no ⌘, ⌃ or ⌥ and isn't a function key.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: UInt32 = 0
        var label = ""
        if flags.contains(.control) { mods |= UInt32(controlKey); label += "⌃" }
        if flags.contains(.option) { mods |= UInt32(optionKey); label += "⌥" }
        if flags.contains(.shift) { mods |= UInt32(shiftKey); label += "⇧" }
        if flags.contains(.command) { mods |= UInt32(cmdKey); label += "⌘" }
        let code = Int(event.keyCode)
        let named: [Int: String] = [
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
            kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
            kVK_F16: "F16", kVK_F17: "F17", kVK_F20: "F20",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_Space: "Space",
        ]
        if let name = named[code] {
            label += name
            guard name.hasPrefix("F") || mods & ~UInt32(shiftKey) != 0 else { return nil }
        } else {
            guard mods & ~UInt32(shiftKey) != 0, let c = event.charactersIgnoringModifiers?.uppercased(), !c.isEmpty,
                  c.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 0xF700 }) else { return nil }
            label += c
        }
        self.init(keyCode: UInt32(code), modifiers: mods, label: label)
    }
}
