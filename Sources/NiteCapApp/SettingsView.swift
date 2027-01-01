import NiteCapCore
import SwiftUI

enum SettingsPage: String, Hashable { case main, keys, dimming, updates, help, about }

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var updater: Updater
    @State var page: SettingsPage = .main

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if page != .main {
                    Button { page = .main } label: { Label("Settings", systemImage: "chevron.left") }.buttonStyle(.link)
                }
                switch page {
                case .main: main
                case .keys: KeysPage()
                case .dimming: DimmingPage()
                case .updates: UpdatesPage()
                case .help: HelpPage()
                case .about: AboutPage()
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 480, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast).font(.callout).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15))).padding(.bottom, 14)
            }
        }
        .onAppear { model.refreshLogin() }
    }

    @ViewBuilder private var main: some View {
        if let v = updater.available?.version {
            HStack {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.accentColor)
                Text("NiteCap \(v) is ready")
                Spacer()
                Button("Update") { page = .updates; updater.install() }.buttonStyle(.borderedProminent).controlSize(.small)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12)))
        }
        if case .failed(let why) = model.state.status { Notice(text: why, color: .red) { page = .help } }
        if model.preferences.functionKeys, !model.functionKeysWorking {
            Notice(text: "F5 and F6 aren't working yet", color: .orange) { page = .keys }
        }
        if !model.startsAtLogin {
            Notice(text: "NiteCap doesn't open at login, so a restart loses your level", color: .orange) { model.setStartsAtLogin(true) }
        }
        Card("Backlight") {
            VStack(alignment: .leading, spacing: 8) {
                LevelSlider()
                HStack {
                    Text(model.levelName).fontWeight(.medium)
                    Spacer()
                    Text(model.statusLine).foregroundStyle(.secondary)
                }.font(.callout)
            }.padding(12)
            Line()
            LinkRow(icon: "keyboard", title: "Keys", status: keysStatus,
                    dot: model.preferences.functionKeys ? (model.functionKeysWorking ? .green : .orange) : .gray) { page = .keys }
            Line()
            LinkRow(icon: "moon.stars", title: "Extra-dim levels", status: dimStatus, dot: nil) { page = .dimming }
        }
        Card("This Mac") {
            SwitchRow(icon: "power", title: "Open at login",
                      status: model.loginNeedsApproval ? "Waiting for your OK in System Settings" : "Brings your level back after a restart",
                      on: Binding(get: { model.startsAtLogin }, set: { model.setStartsAtLogin($0) }))
            Line()
            SwitchRow(icon: "rectangle.bottomthird.inset.filled", title: "Show the level on screen", status: "For a moment, when you press a key",
                      on: Binding(get: { model.preferences.showOverlay }, set: { model.setOverlay($0) }))
        }
        Card("Help") {
            LinkRow(icon: "arrow.triangle.2.circlepath", title: "Updates", status: updatesStatus, dot: updater.available == nil ? nil : .orange) { page = .updates }
            Line()
            LinkRow(icon: "stethoscope", title: "Help and support", status: model.preferences.debugOn ? "Debug mode is on" : "Check everything, make a report", dot: nil) { page = .help }
            Line()
            LinkRow(icon: "info.circle", title: "About", status: "Version \(BuildInfo.version)", dot: nil) { page = .about }
        }
    }

    private var updatesStatus: String {
        if let v = updater.available?.version { return "Version \(v) is ready" }
        return updater.phase == .upToDate ? "Up to date" : model.preferences.checkForUpdates ? "Checks once a day" : "Checks only when you ask"
    }
    private var keysStatus: String {
        let custom = model.preferences.shortcuts.count
        let base = model.preferences.functionKeys ? "F5 dimmer, F6 brighter" : "F5 and F6 left alone"
        return custom == 0 ? base : base + ", \(custom) more shortcut\(custom == 1 ? "" : "s")"
    }
    private var dimStatus: String {
        let n = model.ladder.firstNormalIndex - 1
        return n > 0 ? "\(n) levels under the macOS minimum" : "Not available on this Mac"
    }
}

// MARK: Pages

struct KeysPage: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        PageTitle("Keys", "Change the backlight with one press, like MacBooks used to. Hold a key to keep going.")
        if model.preferences.functionKeys {
            StateCard(color: model.functionKeysWorking ? .green : .orange,
                      title: model.functionKeysWorking ? "F5 and F6 are set up" : "macOS didn't accept the change",
                      text: model.functionKeysWorking ? "⇧F5 turns the light off and back on." : "Turn the switch off and on again.")
        }
        Card("Function keys") {
            SwitchRow(icon: "sun.min", title: "F5 and F6 control the backlight", status: "Replaces Dictation and Do Not Disturb on those keys",
                      on: Binding(get: { model.preferences.functionKeys }, set: { model.setFunctionKeys($0) }))
        }
        InfoNote("Only the MacBook's own keyboard changes, and quitting NiteCap puts the keys back. It uses Apple's hidutil to turn the two keys into F18 and F19, and keeps any other key changes you have. With \u{201C}Use F1, F2, etc. keys as standard function keys\u{201D} on, press Fn with them..")
        Card("Your own shortcuts") {
            ForEach(Array(ShortcutAction.allCases.enumerated()), id: \.element) { i, action in
                if i > 0 { Line() }
                RecorderRow(action: action)
            }
        }
        if !model.refusedShortcuts.isEmpty {
            Text("Another app already uses \(model.refusedShortcuts.joined(separator: ", ")).").font(.caption).foregroundStyle(.orange)
        }
    }
}

struct RecorderRow: View {
    @EnvironmentObject var model: AppModel
    let action: ShortcutAction
    @State private var monitor: Any?
    @State private var hint = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                if monitor != nil {
                    Text(hint ? "Add ⌘, ⌥ or ⌃, or use a function key" : "Press the keys, or Esc to cancel").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let s = model.preferences.shortcuts[action], monitor == nil {
                Button { model.setShortcut(nil, for: action) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove \(s.label)")
            }
            Button(monitor != nil ? "Listening…" : model.preferences.shortcuts[action]?.label ?? "Set") { monitor == nil ? listen() : stop() }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .onDisappear { stop() }
    }

    private func listen() {
        hint = false
        model.pauseShortcuts(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            if let s = Shortcut(event: event) { stop(); model.setShortcut(s, for: action) } else { hint = true }
            return nil
        }
    }
    private func stop() {
        guard let m = monitor else { return }
        NSEvent.removeMonitor(m)
        monitor = nil
        model.pauseShortcuts(false)
    }
}

struct DimmingPage: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        PageTitle("Extra-dim levels", "Levels darker than macOS allows. NiteCap has to hold them there, and the darkest can flicker a little.")
        StateCard(color: model.statusColor, title: model.statusLine, text: "Now at \(model.levelName.lowercased()).")
        Card("Steadiness") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tune for this Mac").fontWeight(.medium)
                Text("Tries three ways of holding a dim level, counts how often the light slips, and keeps the best. It takes about two and a half minutes. The keys change brightness a few times.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let t = model.state.tuning {
                    HStack { ProgressView(value: t); Button("Stop") { model.cancelTuning() } }
                } else {
                    Button("Tune now") { model.tune() }.disabled(model.ladder.firstNormalIndex < 2)
                }
                if let note = model.tuningNote { Text(note).font(.callout) }
            }.padding(12)
            Line()
            HStack {
                Text("Method")
                Spacer()
                Picker("Method", selection: Binding(get: { model.preferences.method }, set: { model.setMethod($0) })) {
                    ForEach(HoldMethod.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().fixedSize().disabled(model.state.tuning != nil)
            }.padding(.horizontal, 12).padding(.vertical, 9)
            if let results = model.preferences.tuning {
                Line()
                VStack(spacing: 5) {
                    ForEach(results, id: \.method) { r in
                        HStack {
                            Text(r.method.title)
                            Spacer()
                            Text(String(format: "%.1f slips a minute", r.slipsPerMinute)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }.font(.callout).padding(12)
            }
        }
        InfoNote("A very slow fade between the macOS minimum and off passes through darker steps on the way. NiteCap reads the backlight's hardware step many times a second and turns the fade around before the light leaves the step you chose. Steady works out where the light is inside its step and corrects itself after every slip. Hands off lets it drift the slow way and steps in when it slips. Timed turns around on a fixed beat.")
    }
}

struct UpdatesPage: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var updater: Updater
    var body: some View {
        PageTitle("Updates", "One click downloads the new version, installs it and opens NiteCap again. Your level and settings stay.")
        StateCard(color: color, title: title, text: text)
        switch updater.phase {
        case .downloading(_, let p): ProgressView(value: p)
        case .checking, .installing: ProgressView().progressViewStyle(.linear)
        case .available(let r):
            HStack {
                Button("Update to \(r.version)") { updater.install() }.buttonStyle(.borderedProminent).controlSize(.large)
                Link("What's new", destination: Updater.page)
            }
        case .failed:
            HStack { Button("Try again") { updater.check() }; Link("Download it from GitHub", destination: Updater.page) }
        case .idle, .upToDate: Button("Check for updates") { updater.check() }
        }
        Card("") {
            SwitchRow(icon: "calendar", title: "Check once a day", status: "Only tells you; you choose when to update",
                      on: Binding(get: { model.preferences.checkForUpdates }, set: { model.setCheckForUpdates($0) }))
        }
        InfoNote("A check asks GitHub for the newest version number and sends nothing about you or your Mac beyond what any web request does. An update is installed only if it's signed by the same developer as this copy and notarized by Apple. If anything goes wrong, the version you have stays. You may be asked for your password if somebody else installed NiteCap.")
    }

    private var color: Color {
        switch updater.phase {
        case .failed: return .red
        case .available: return .orange
        case .upToDate: return .green
        default: return model.updateResult?.hasPrefix("Updated") == true ? .green : .gray
        }
    }
    private var title: String {
        switch updater.phase {
        case .idle: return model.updateResult ?? "Version \(BuildInfo.version)"
        case .checking: return "Checking…"
        case .upToDate: return "You have the newest version"
        case .available(let r): return "NiteCap \(r.version) is ready"
        case .downloading(let v, _): return "Downloading \(v)"
        case .installing(let v): return "Installing \(v)"
        case .failed: return "That didn't work"
        }
    }
    private var text: String {
        switch updater.phase {
        case .failed(let why): return why
        case .downloading, .installing: return "NiteCap closes and opens again by itself."
        case .idle where model.updateResult == nil: return "Not checked since NiteCap opened."
        default: return "You have version \(BuildInfo.version)."
        }
    }
}

struct HelpPage: View {
    @EnvironmentObject var model: AppModel
    @State private var checks: [Check]?
    @State private var confirmDelete = false
    var body: some View {
        PageTitle("Help and support", "Find out what's wrong, or make a file that tells us.")
        Card("Check everything") {
            VStack(alignment: .leading, spacing: 9) {
                Button("Check now") { checks = Report.checks(model.facts()) }
                ForEach(checks ?? [], id: \.title) { c in
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(c.verdict == .good ? Color.green : c.verdict == .warning ? .orange : .red).frame(width: 8, height: 8).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.title).fontWeight(.medium)
                            Text(c.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }
        Card("Report") {
            SwitchRow(icon: "ladybug", title: "Debug mode", status: "Records every step of the light. Turns itself off after a week",
                      on: Binding(get: { model.preferences.debugOn }, set: { model.setDebug($0) }))
            Line()
            HStack {
                Button("Save report") { model.saveReport() }
                Button("Mark this moment") { model.markMoment() }
                Spacer()
                if confirmDelete {
                    Button("Delete record", role: .destructive) { model.clearTrace(); confirmDelete = false }.tint(.red)
                    Button("Keep") { confirmDelete = false }
                } else {
                    Button("Delete…") { confirmDelete = true }
                }
            }.padding(12)
        }
        InfoNote("The report is one text file in Downloads: what was checked, how the light behaved and what NiteCap did. It leaves out your name, folders, serial number and anything you type. Nothing is sent anywhere.")
        Link("Report a problem on GitHub", destination: BuildInfo.repo.appendingPathComponent("issues"))
    }
}

struct AboutPage: View {
    var body: some View {
        PageTitle("About NiteCap", "Keyboard backlight keys, and levels for a dark room.")
        Card("") {
            HStack { Text("Version"); Spacer(); Text(BuildInfo.version).foregroundStyle(.secondary) }.padding(12)
            Line()
            HStack { Text("License"); Spacer(); Text("MIT").foregroundStyle(.secondary) }.padding(12)
        }
        Link("Source code", destination: BuildInfo.repo)
    }
}

// MARK: Pieces

struct PageTitle: View {
    let title: String, text: String
    init(_ title: String, _ text: String) { self.title = title; self.text = text }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title2.weight(.semibold))
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
struct Card<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !title.isEmpty { Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4) }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.1)))
        }
    }
}
struct Line: View { var body: some View { Divider().padding(.leading, 12) } }
struct RowLabel: View {
    let icon: String, title: String, status: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13)).frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.indigo.opacity(0.16))).foregroundStyle(Color.indigo)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
struct LinkRow: View {
    let icon: String, title: String, status: String, dot: Color?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                RowLabel(icon: icon, title: title, status: status)
                Spacer()
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }.padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct SwitchRow: View {
    let icon: String, title: String, status: String
    @Binding var on: Bool
    var body: some View {
        HStack {
            RowLabel(icon: icon, title: title, status: status)
            Spacer()
            Toggle(title, isOn: $on).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }.padding(.horizontal, 12).padding(.vertical, 9)
    }
}
struct Notice: View {
    let text: String, color: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color); Text(text); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                .padding(12).contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.12)))
        }.buttonStyle(.plain)
    }
}
struct StateCard: View {
    let color: Color, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10).padding(.top, 4)
            VStack(alignment: .leading, spacing: 2) { Text(title).fontWeight(.semibold); Text(text).font(.callout).foregroundStyle(.secondary) }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.1)))
    }
}
struct InfoNote: View {
    let text: String
    @State private var open = false
    init(_ text: String) { self.text = text }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: { Label("How it works", systemImage: "info.circle") }.buttonStyle(.link)
            if open {
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
            }
        }
    }
}
