import AppKit
import NiteCapCore

struct UpdateError: Error { let message: String; init(_ m: String) { message = m } }

/// One click in Settings: downloads the newest NiteCap, checks who made it, swaps it in and opens it again.
@MainActor
final class Updater: ObservableObject {
    enum Phase: Equatable {
        case idle, checking, upToDate
        case available(Release)
        case downloading(String, Double)
        case installing(String)
        case failed(String)
    }
    @Published private(set) var phase: Phase = .idle

    static let page = BuildInfo.repo.appendingPathComponent("releases/latest")
    /// CI points this at a file to try a whole update. It opens no door: whatever it names still has to be newer,
    /// signed by NiteCap's own developer and notarized.
    private nonisolated static var api: URL {
        ProcessInfo.processInfo.environment["NITECAP_UPDATE_API"].flatMap(URL.init(string:))
            ?? URL(string: "https://api.github.com/repos/au12/NiteCap/releases/latest")!
    }

    private let log: (String, String) -> Void
    /// Called when the new version is ready, just before quitting.
    var beforeQuit: () -> Void = {}
    private var work: Task<Void, Never>?

    init(log: @escaping (String, String) -> Void) { self.log = log }

    var busy: Bool {
        switch phase { case .checking, .downloading, .installing: return true; default: return false }
    }
    var available: Release? { if case .available(let r) = phase { return r }; return nil }

    func demo() { phase = .available(Release(version: "0.3.0", zip: nil)) }

    /// `quietly` is the daily check: a failure is only logged, since nobody asked.
    func check(quietly: Bool = false, thenInstall: Bool = false) {
        guard !busy else { return }
        if !quietly { phase = .checking }
        work = Task {
            do {
                let release = try await Self.latest()
                if Release.isNewer(release.version, than: BuildInfo.version) {
                    log("update", "\(release.version) is out")
                    phase = .available(release)
                    if thenInstall { await run(release) }
                } else {
                    phase = quietly ? .idle : .upToDate
                }
            } catch {
                let message = (error as? UpdateError)?.message ?? error.localizedDescription
                log(quietly ? "update" : "error", "update check: \(message)")
                if !quietly { phase = .failed(message) }
            }
        }
    }

    func install() {
        guard let release = available else { return }
        work = Task { await run(release) }
    }

    private func run(_ release: Release) async {
        var folder: URL?
        do {
            guard let zip = release.zip else { throw UpdateError("NiteCap \(release.version) is still being put together. Try again in a few minutes.") }
            let target = try Self.installedApp()
            guard let team = await Task.detached(operation: { Self.team(of: target) }).value else { throw UpdateError("This NiteCap was built from source, so it can't update itself.") }
            let work = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
            folder = work
            log("update", "\(BuildInfo.version) to \(release.version)")
            phase = .downloading(release.version, 0)
            let file = work.appendingPathComponent("NiteCap.zip")
            try await Download().run(zip, to: file) { fraction in
                Task { @MainActor [weak self] in
                    if case .downloading(let v, _) = self?.phase { self?.phase = .downloading(v, fraction) }
                }
            }
            phase = .installing(release.version)
            let app = try await Task.detached { try Self.unpack(file, in: work, version: release.version, team: team) }.value
            try Self.startSwap(new: app, target: target, folder: work)
            beforeQuit()
            NSApp.terminate(nil)
        } catch {
            if let folder { try? FileManager.default.removeItem(at: folder) }
            let message = (error as? UpdateError)?.message ?? error.localizedDescription
            log("error", "update: \(message)")
            phase = .failed(message)
        }
    }

    // MARK: Steps

    private nonisolated static func latest() async throws -> Release {
        var request = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("NiteCap", forHTTPHeaderField: "User-Agent")
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw UpdateError("GitHub couldn't be reached. \(error.localizedDescription)") }
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            throw UpdateError(status == 403 || status == 429
                ? "GitHub is limiting how often it's asked from your network. Try again in an hour."
                : "GitHub didn't say what the newest version is (it answered \(status)).")
        }
        do { return try Release(json: data) } catch { throw UpdateError("GitHub's answer couldn't be read.") }
    }

    private static func installedApp() throws -> URL {
        let app = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard app.pathExtension == "app" else { throw UpdateError("NiteCap isn't running as an app, so it can't update itself.") }
        if app.path.contains("/AppTranslocation/") {
            throw UpdateError("macOS is running NiteCap from a temporary copy. Move it to Applications, open it there, and try again.")
        }
        return app
    }

    private nonisolated static func tool(_ path: String, _ arguments: [String]) -> (ok: Bool, output: String) {
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (false, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }

    /// The Apple developer team that signed an app; nil when nobody did.
    private nonisolated static func team(of app: URL) -> String? {
        let prefix = "TeamIdentifier="
        let line = tool("/usr/bin/codesign", ["-dvv", app.path]).output.split(separator: "\n").first { $0.hasPrefix(prefix) }
        guard let id = line?.dropFirst(prefix.count), id.count == 10, id.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return String(id)
    }

    private nonisolated static func unpack(_ zip: URL, in folder: URL, version: String, team: String) throws -> URL {
        let out = folder.appendingPathComponent("new", isDirectory: true)
        guard tool("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]).ok else { throw UpdateError("The download is damaged. Try again.") }
        let app = out.appendingPathComponent("NiteCap.app", isDirectory: true)
        // Who made it comes first; nothing in it is believed before that.
        let requirement = "=anchor apple generic and identifier \"com.au12.nitecap\" and certificate leaf[subject.OU] = \"\(team)\""
        guard tool("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R", requirement, app.path]).ok else {
            throw UpdateError("The download isn't signed by NiteCap's developer, so it wasn't installed.")
        }
        guard tool("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path]).ok else {
            throw UpdateError("Apple hasn't checked this download, so it wasn't installed.")
        }
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleShortVersionString"] as? String == version else { throw UpdateError("The download isn't version \(version).") }
        return app
    }

    /// Starts the scripts on their own, so they outlive this app.
    private static func startSwap(new: URL, target: URL, folder: URL) throws {
        let swap = folder.appendingPathComponent("swap.sh"), update = folder.appendingPathComponent("update.sh")
        try UpdateScripts.swap.write(to: swap, atomically: true, encoding: .utf8)
        try UpdateScripts.update.write(to: update, atomically: true, encoding: .utf8)
        let logs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/NiteCap", isDirectory: true)
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "log=\"$1\"; shift; nohup /bin/sh \"$0\" \"$@\" > \"$log\" 2>&1 < /dev/null &", update.path,
                       logs.appendingPathComponent("update.log").path,
                       String(ProcessInfo.processInfo.processIdentifier), new.path, target.path, folder.path, swap.path]
        var environment = ProcessInfo.processInfo.environment
        environment["NITECAP_UPDATE_API"] = nil
        p.environment = environment
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { throw UpdateError("The update couldn't be started.") }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError("The update couldn't be started.") }
    }
}

/// One download, with its progress.
private final class Download: @unchecked Sendable {
    private var observation: NSKeyValueObservation?

    func run(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
            let task = URLSession.shared.downloadTask(with: request) { file, response, error in
                if let error { return done.resume(throwing: UpdateError("The download stopped. \(error.localizedDescription)")) }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                guard let file, status == 200 else { return done.resume(throwing: UpdateError("The download didn't work (GitHub answered \(status)).")) }
                // The file is gone once this returns.
                do { try FileManager.default.moveItem(at: file, to: destination); done.resume() } catch { done.resume(throwing: error) }
            }
            observation = task.progress.observe(\.fractionCompleted) { p, _ in progress(p.fractionCompleted) }
            task.resume()
        }
        observation = nil
    }
}
