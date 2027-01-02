// A menu bar icon with its menu open, so macOS's own highlight can be compared with NiteCap's. For macos27.yml.
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
item.button?.image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil)
let menu = NSMenu()
menu.addItem(withTitle: "Open", action: nil, keyEquivalent: "")
item.menu = menu
DispatchQueue.main.asyncAfter(deadline: .now() + 1) { item.button?.performClick(nil) }
app.run()
