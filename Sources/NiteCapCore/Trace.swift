import Foundation

/// What the app has been doing. Warnings and the main events are always kept, in memory and in one small file;
/// every hardware step is added only in debug mode.
public final class Trace: @unchecked Sendable {
    public static let maxBytes = 1_000_000
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.au12.nitecap.trace", qos: .utility)
    private let file: URL?
    private var lines: [String] = []
    private var debug = false
    private let stamp: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    public init(file: URL?) {
        self.file = file
        if let file, let old = try? String(contentsOf: file, encoding: .utf8) {
            lines = old.split(separator: "\n").suffix(4000).map(String.init)
        }
    }

    public var isDebug: Bool {
        get { lock.withLock { debug } }
        set { lock.withLock { debug = newValue } }
    }

    public func add(_ category: String, _ message: String) {
        lock.lock()
        let line = "\(stamp.string(from: Date())) \(category.padding(toLength: 7, withPad: " ", startingAt: 0)) \(Trace.scrub(message))"
        lines.append(line)
        if lines.count > 5000 { lines.removeFirst(1000) }
        lock.unlock()
        guard let file else { return }
        queue.async { Trace.append(line + "\n", to: file) }
    }

    public func detail(_ category: String, _ message: @autoclosure () -> String) {
        if isDebug { add(category, message()) }
    }

    public func recent(_ count: Int = 5000) -> [String] { lock.withLock { Array(lines.suffix(count)) } }

    public func clear() {
        lock.withLock { lines = [] }
        if let file { queue.sync { try? FileManager.default.removeItem(at: file) } }
    }

    public func flush() { queue.sync {} }

    /// Home folders, email addresses and network addresses never reach the file.
    public static func scrub(_ text: String) -> String {
        var s = String(text.prefix(2000))     // keeps the patterns below quick, whatever comes in
        for (pattern, with) in [(#"/Users/[^/\s]+"#, "~"), (#"[\w.+-]{1,64}@[\w-]{1,64}\.[\w.]{1,64}"#, "<email>"), (#"\b\d{1,3}(\.\d{1,3}){3}\b"#, "<address>")] {
            s = s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        return s.replacingOccurrences(of: "\n", with: " ")
    }

    private static func append(_ text: String, to file: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int, size > maxBytes,
           let all = try? String(contentsOf: file, encoding: .utf8) {
            try? all.suffix(maxBytes / 2).drop { $0 != "\n" }.dropFirst().description.write(to: file, atomically: true, encoding: .utf8)
        }
        guard let handle = try? FileHandle(forWritingTo: file) else {
            try? text.write(to: file, atomically: true, encoding: .utf8)
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(text.utf8))
    }
}
