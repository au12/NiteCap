import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func face(_ w: Double, _ h: Double) -> NSImage {
    let i = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
        NSColor.black.withAlphaComponent(0.1).set(); NSBezierPath(roundedRect: r, xRadius: h/2, yRadius: h/2).fill()
        NSColor.black.set(); NSBezierPath(rect: NSRect(x: r.midX-6, y: r.midY-6, width: 12, height: 12)).stroke(); return true }
    i.isTemplate = true; return i
}
var items: [NSStatusItem] = []
func make() -> NSStatusItem { let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); i.button?.image = NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil); items.append(i); return i }
let native = make(); let plain1 = make(); let a = make(); let plain2 = make(); let b = make(); let plain3 = make(); let c = make(); let plain4 = make(); let d = make()
let menu = NSMenu(); menu.addItem(withTitle: "Open", action: nil, keyEquivalent: ""); native.menu = menu
func dump(_ v: NSView, _ n: Int = 0) { print(String(repeating: "  ", count: n), type(of: v), v.frame, "clips", v.clipsToBounds); v.subviews.forEach { dump($0, n+1) } }
DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
    if let v = a.button?.window?.contentView { dump(v) }
    // a: bigger image, unscaled, unclipped
    a.button?.imageScaling = .scaleNone; a.button?.clipsToBounds = false; a.button?.image = face(42, 24)
    // b: capsule view behind the button, in the window
    if let btn = b.button, let host = btn.window?.contentView {
        let v = NSView(frame: NSRect(x: host.bounds.midX-19, y: host.bounds.midY-12, width: 38, height: 24)); v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.1).cgColor; v.layer?.cornerRadius = 12
        host.addSubview(v, positioned: .below, relativeTo: nil)
    }
    // c: overflowing subview in the button
    if let btn = c.button { btn.clipsToBounds = false
        let v = NSImageView(frame: NSRect(x: btn.bounds.midX-21, y: btn.bounds.midY-12, width: 42, height: 24)); v.image = face(42, 24); v.imageScaling = .scaleNone; btn.addSubview(v) }
    // d: longer item
    d.length = 42; d.button?.image = face(42, 24)
    if let v = d.button?.window?.contentView { dump(v) }
    fflush(stdout)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 2) { native.button?.performClick(nil) }
app.run()
