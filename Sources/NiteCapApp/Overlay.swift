import AppKit
import SwiftUI

@MainActor
final class OverlayLevel: ObservableObject {
    @Published var fraction = 0.0
    @Published var name = ""
}

/// Shows the level when a key is pressed, where macOS shows its own brightness: under the menu bar, on the right.
@MainActor
final class Overlay {
    static let size = NSSize(width: 292, height: 64)
    private let level = OverlayLevel()
    private lazy var panel = make()
    private var hide: DispatchWorkItem?
    private var shows = 0

    func show(fraction: Double, name: String, stay: Bool = false) {
        level.fraction = fraction
        level.name = name
        shows += 1
        hide?.cancel()
        // The MacBook's own screen, since this is about its keyboard.
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
        } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.maxX - Self.size.width - 12, y: area.maxY - Self.size.height - 10))
        }
        // Through the animator, which also ends a fade-out in progress.
        NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 }
        panel.orderFrontRegardless()
        guard !stay else { return }
        let mine = shows
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.fadeOut(mine) } }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    var windowNumber: Int { panel.windowNumber }

    private func fadeOut(_ show: Int) {
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { if let self, self.shows == show { self.panel.orderOut(nil) } }
        })
    }

    private func make() -> NSPanel {
        let frame = NSRect(origin: .zero, size: Self.size)
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // Frosted, in the shape of the system's overlay. Not Liquid Glass: see AGENTS.md.
        let back = NSVisualEffectView(frame: frame)
        back.material = .popover
        back.blendingMode = .behindWindow
        back.state = .active
        let radius = 22.0
        let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        back.maskImage = mask
        let content = NSHostingView(rootView: OverlayView(level: level))
        content.frame = frame
        content.autoresizingMask = [.width, .height]
        back.addSubview(content)
        p.contentView = back
        return p
    }
}

struct OverlayView: View {
    @ObservedObject var level: OverlayLevel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Keyboard").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(level.name).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 8) {
                Image(systemName: "light.min").font(.system(size: 12, weight: .semibold)).frame(width: 16)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.18))
                        Capsule().fill(Color.primary.opacity(0.9)).frame(width: level.fraction > 0 ? max(level.fraction * g.size.width, 4) : 0)
                    }
                }.frame(height: 4)
                Image(systemName: "light.max").font(.system(size: 13, weight: .semibold)).frame(width: 18)
            }
        }
        .padding(.horizontal, 17)
        .frame(width: Overlay.size.width, height: Overlay.size.height)
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.primary.opacity(0.12)))
    }
}
