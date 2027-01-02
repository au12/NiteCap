import AppKit
import KeyboardBridge
import NiteCapCore
import SwiftUI

// `NiteCap --check` prints whether this macOS still has what NiteCap needs, then ends. CI runs it.
if CommandLine.arguments.contains("--check") {
    let missing = NCKeyboard.missingCalls()
    print(NCKeyboard().hardwareSummary(), terminator: "")
    print("key changes readable: \(KeyRemapper.current() != nil)")
    exit(missing.isEmpty ? 0 : 1)
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var capsule: MenuCapsule?
    private var settings: NSWindow?
    private let model = AppModel.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        let first = !model.preferences.hasRunBefore
        model.start()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = MenuIcon.image
        item.button?.target = self
        item.button?.action = #selector(toggle)
        self.item = item
        // As macOS does with its own icons for brightness and volume.
        model.overlay.onVisible = { [weak self] visible in
            self?.light(visible)
        }
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: menuView)
        if let i = CommandLine.arguments.firstIndex(of: "--shot") { shot(Array(CommandLine.arguments[(i + 1)...])) }
        else if model.updateResult != nil { showSettings(.updates) }
        else if first || model.hasNews { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.toggle() } }
    }

    /// macOS 27 draws the menu bar in another process and ignores `highlight` (Apple's FB23330269). Its new way,
    /// `expandedInterfaceDelegate`, only works for clicks. So there NiteCap puts a capsule behind its icon.
    private func light(_ on: Bool) {
        guard let button = item?.button else { return }
        if #available(macOS 27, *) {
            if on, !popover.isShown {
                if capsule?.window == nil { capsule = MenuCapsule.place(behind: button) }
            } else {
                capsule?.removeFromSuperview()
                capsule = nil
            }
        } else {
            button.highlight(on || popover.isShown)
        }
    }

    private var menuView: some View {
        MenuView(openSettings: { [weak self] in self?.showSettings() }).environmentObject(model).environmentObject(model.updater)
    }

    @objc private func toggle() {
        guard let button = item?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        capsule?.removeFromSuperview()
        capsule = nil
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Opening NiteCap again, from Finder or Spotlight, shows the settings: the menu bar icon may be hidden behind a notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func showSettings(_ page: SettingsPage = .main) {
        popover.performClose(nil)
        let window = settings ?? makeWindow()
        settings = window
        window.contentViewController = NSHostingController(rootView: SettingsView(page: page).environmentObject(model).environmentObject(model.updater))
        window.title = "NiteCap"
        if !window.isVisible { center(window) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// In the middle of the screen, clear of the menu bar, so it doesn't look like a part of the menu.
    /// The size is set first: until it's drawn, the window is as small as its empty content.
    private func center(_ window: NSWindow) {
        window.setContentSize(SettingsView.size)
        guard let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return window.center() }
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: (area.midX - size.width / 2).rounded(), y: max((area.midY - size.height / 2).rounded(), area.minY)))
    }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        return w
    }

    /// Demo windows for the README's pictures: writes the window's number for `screencapture -l`.
    private func shot(_ arguments: [String]) {
        let name = arguments.first ?? "main"
        if arguments.contains("dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if name == "news" { model.demoNews() }
        if name == "updates" || name == "update" { model.updater.demo() }
        if ["menu", "news", "icon"].contains(name) {
            let w = makeWindow()
            w.contentViewController = name == "menu" ? NSHostingController(rootView: AnyView(menuView))
                : name == "news" ? NSHostingController(rootView: AnyView(menuView))
                : name == "icon" ? NSHostingController(rootView: AnyView(HStack(spacing: 24) {
                    Image(nsImage: MenuIcon.image)
                    Image(nsImage: MenuIcon.image).resizable().frame(width: 144, height: 144)
                }.padding(24)))
                : NSHostingController(rootView: AnyView(EmptyView()))
            w.title = "NiteCap"
            w.center()
            settings = w
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        } else if name == "press" {
            // What F6 does, twice, two seconds from now.
            for wait in [2, 2.4] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { MainActor.assumeIsolated { self.model.perform(.brighter, fromKey: true) } } }
        } else if name != "overlay" {
            showSettings(SettingsPage(rawValue: name) ?? .main)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let overlay = name == "overlay" ? self.model.demoOverlay() : nil
            if let w = self.settings, let screen = w.screen { print("settings window \(w.frame) in \(screen.visibleFrame)") }
            print("menu bar icon \(self.item?.button?.effectiveAppearance.name.rawValue ?? "missing"), capsule \(self.capsule?.frame ?? .zero)"); fflush(stdout)
            try? "\(overlay ?? self.settings?.windowNumber ?? 0)".write(toFile: "/tmp/nitecap-window", atomically: true, encoding: .utf8)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model.willQuit() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

// Ended by a shutdown or the installer: put the keys back first.
signal(SIGTERM, SIG_IGN)
let terminated = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
terminated.setEventHandler { NSApp.terminate(nil) }
terminated.resume()

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
