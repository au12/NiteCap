import Foundation

/// Swaps of one key for another, as macOS `hidutil` keeps them.
public struct KeyMapping: Codable, Equatable, Hashable, Sendable {
    public var source: UInt64
    public var destination: UInt64
    public init(_ source: UInt64, _ destination: UInt64) { self.source = source; self.destination = destination }
}

public enum KeyMap {
    public static let dictation: UInt64 = 0xC000000CF       // F5 on Apple silicon MacBooks
    public static let doNotDisturb: UInt64 = 0x10000009B    // F6
    public static let f18: UInt64 = 0x70000006D
    public static let f19: UInt64 = 0x70000006E
    /// F5 and F6 become F18 and F19, which no Mac keyboard has, so a shortcut on them clashes with nothing.
    public static let ours = [KeyMapping(dictation, f18), KeyMapping(doNotDisturb, f19)]
    /// Only the MacBook's own keyboard; an external one keeps its keys.
    public static let matching = #"{"Product":"Apple Internal Keyboard / Trackpad"}"#

    private static let sourceKey = "HIDKeyboardModifierMappingSrc"
    private static let destinationKey = "HIDKeyboardModifierMappingDst"

    /// Reads what `hidutil property --get UserKeyMapping` prints. The built-in keyboard is several services to macOS,
    /// each with a list of its own or none, so this gathers them all. Nil means it couldn't be understood.
    public static func parse(_ output: String) -> [KeyMapping]? {
        var out: [KeyMapping] = []
        var rest = output[...]
        while let open = rest.firstIndex(of: "(") {
            guard let close = rest[open...].firstIndex(of: ")") else { return nil }
            for block in rest[rest.index(after: open)..<close].split(separator: "}") {
                guard let brace = block.firstIndex(of: "{") else { continue }
                var values: [String: UInt64] = [:]
                for line in block[block.index(after: brace)...].split(separator: ";") {
                    let parts = line.split(separator: "=", maxSplits: 1).map {
                        $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\t"))
                    }
                    if parts.count == 2, let n = UInt64(parts[1]) { values[parts[0]] = n }
                }
                guard let s = values[sourceKey], let d = values[destinationKey] else { return nil }
                if !out.contains(KeyMapping(s, d)) { out.append(KeyMapping(s, d)) }
            }
            rest = rest[rest.index(after: close)...]
        }
        return out.isEmpty && output.contains("{") ? nil : out
    }

    public static func json(_ mappings: [KeyMapping]) -> String {
        let list = mappings.map { "{\"\(sourceKey)\":\($0.source),\"\(destinationKey)\":\($0.destination)}" }
        return "{\"UserKeyMapping\":[\(list.joined(separator: ","))]}"
    }

    /// Adds ours, keeping every other swap. `displaced` are the ones ours stand in for, to put back later.
    public static func adding(to current: [KeyMapping]) -> (new: [KeyMapping], displaced: [KeyMapping]) {
        let sources = Set(ours.map(\.source))
        let others = current.filter { !sources.contains($0.source) }
        let displaced = current.filter { sources.contains($0.source) && !ours.contains($0) }
        return (others + ours, displaced)
    }

    public static func removing(from current: [KeyMapping], restoring displaced: [KeyMapping]) -> [KeyMapping] {
        current.filter { !ours.contains($0) } + displaced
    }
}
