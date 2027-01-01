import AppKit
import SwiftUI

/// The small panel that shows the level when a key is pressed.
@MainActor
final class Overlay {
    private var panel: NSPanel?
    private var hide: DispatchWorkItem?

    func show(fraction: Double, name: String, lit: Bool) {
        let view = NSHostingView(rootView: OverlayView(fraction: fraction, name: name, lit: lit))
        let size = NSSize(width: 240, height: 64)
        let panel = self.panel ?? make(size)
        self.panel = panel
        view.frame = NSRect(origin: .zero, size: size)
        panel.contentView = view
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.minY + 48))
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem { [weak panel] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel?.animator().alphaValue = 0 },
                                                 completionHandler: { if panel?.alphaValue == 0 { panel?.orderOut(nil) } })
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }

    private func make(_ size: NSSize) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return p
    }
}

struct OverlayView: View {
    let fraction: Double
    let name: String
    let lit: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: lit ? "light.max" : "light.min").font(.system(size: 18)).frame(width: 24)
            VStack(alignment: .leading, spacing: 6) {
                Text(name).font(.system(size: 12, weight: .medium))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.15))
                        Capsule().fill(Color.primary.opacity(0.85)).frame(width: max(fraction * g.size.width, lit ? 5 : 0))
                    }
                }.frame(height: 5)
            }
        }
        .padding(.horizontal, 16)
        .frame(width: 240, height: 64)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
    }
}
