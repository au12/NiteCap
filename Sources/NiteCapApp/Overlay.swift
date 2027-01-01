import AppKit
import SwiftUI

@MainActor
final class OverlayLevel: ObservableObject {
    @Published var fraction = 0.0
    @Published var name = ""
}

/// macOS has changed its brightness overlay twice, so NiteCap's follows the version it runs on.
enum OverlayStyle: String {
    /// macOS 14 and 15: a square near the bottom of the screen.
    case square
    /// macOS 26: a rounded panel with a title, top right.
    case titled
    /// macOS 27: a pill with a bar in 16 parts, top right. Measured from a screenshot of 27.2.1.
    case pill

    static let current: OverlayStyle = {
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--style"), i + 1 < arguments.count, let s = OverlayStyle(rawValue: arguments[i + 1]) { return s }
        switch ProcessInfo.processInfo.operatingSystemVersion.majorVersion {
        case ...15: return .square
        case 26: return .titled
        default: return .pill
        }
    }()

    var size: NSSize {
        switch self {
        case .square: return NSSize(width: 200, height: 200)
        case .titled: return NSSize(width: 292, height: 64)
        case .pill: return NSSize(width: 308, height: 65)
        }
    }
    var radius: Double {
        switch self {
        case .square: return 18
        case .titled: return 22
        case .pill: return 32
        }
    }
    func origin(on screen: NSScreen) -> NSPoint {
        let area = screen.visibleFrame
        switch self {
        case .square: return NSPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + 140)
        case .titled, .pill: return NSPoint(x: area.maxX - size.width - 10, y: area.maxY - size.height - 10)
        }
    }
}

/// Shows the level when a key is pressed, where and how this macOS shows its own brightness.
@MainActor
final class Overlay {
    private let style = OverlayStyle.current
    private let level = OverlayLevel()
    private lazy var panel = make()
    private var hide: DispatchWorkItem?
    private var shows = 0
    /// True as it appears, false as it starts to go: the menu bar icon lights up with it.
    var onVisible: (Bool) -> Void = { _ in }

    func show(fraction: Double, name: String, stay: Bool = false) {
        level.fraction = fraction
        level.name = name
        shows += 1
        hide?.cancel()
        // The MacBook's own screen, since this is about its keyboard.
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
        } ?? NSScreen.main
        if let screen { panel.setFrameOrigin(style.origin(on: screen)) }
        // Through the animator, which also ends a fade-out in progress.
        NSAnimationContext.runAnimationGroup { $0.duration = 0; panel.animator().alphaValue = 1 }
        panel.orderFrontRegardless()
        onVisible(true)
        guard !stay else { return }
        let mine = shows
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.fadeOut(mine) } }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    var windowNumber: Int { panel.windowNumber }

    private func fadeOut(_ show: Int) {
        onVisible(false)
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; panel.animator().alphaValue = 0 }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { if let self, self.shows == show { self.panel.orderOut(nil) } }
        })
    }

    private func make() -> NSPanel {
        let frame = NSRect(origin: .zero, size: style.size)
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
        back.material = .hudWindow
        back.blendingMode = .behindWindow
        back.state = .active
        let radius = style.radius
        let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        back.maskImage = mask
        let content = NSHostingView(rootView: OverlayView(level: level, style: style))
        content.frame = frame
        content.autoresizingMask = [.width, .height]
        back.addSubview(content)
        p.contentView = back
        return p
    }
}

struct OverlayView: View {
    @ObservedObject var level: OverlayLevel
    let style: OverlayStyle

    var body: some View {
        content
            .frame(width: style.size.width, height: style.size.height)
            .overlay(RoundedRectangle(cornerRadius: style.radius).strokeBorder(Color.primary.opacity(style == .square ? 0 : 0.18), lineWidth: 0.75))
            .accessibilityElement()
            .accessibilityLabel("Keyboard brightness, \(level.name)")
    }

    @ViewBuilder private var content: some View {
        switch style {
        case .pill:
            // Sizes and sides as macOS has them; the wording and the bar together are in the middle.
            ZStack(alignment: .topLeading) {
                Image(systemName: "light.max").font(.system(size: 21, weight: .medium)).frame(width: 28, height: 28).offset(x: 21, y: 18.5)
                Text(level.name).font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1).offset(x: 62, y: 17.5)
                SegmentedBar(fraction: level.fraction, gap: 1).clipShape(Capsule()).frame(width: 214, height: 4).offset(x: 62, y: 40)
            }
            .frame(width: style.size.width, height: style.size.height, alignment: .topLeading)
        case .titled:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Keyboard").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(level.name).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
                }
                HStack(spacing: 8) {
                    Image(systemName: "light.min").font(.system(size: 12, weight: .semibold)).frame(width: 16)
                    SegmentedBar(fraction: level.fraction, parts: 1).clipShape(Capsule()).frame(height: 4)
                    Image(systemName: "light.max").font(.system(size: 13, weight: .semibold)).frame(width: 18)
                }
            }
            .padding(.horizontal, 17)
        case .square:
            VStack(spacing: 0) {
                Spacer()
                Image(systemName: "light.max").font(.system(size: 64)).foregroundStyle(.secondary)
                Spacer()
                Text(level.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).monospacedDigit().padding(.bottom, 10)
                SegmentedBar(fraction: level.fraction, gap: 1).frame(width: 161, height: 8).padding(.bottom, 20)
            }
        }
    }
}

/// A bar in equal parts. A part can be partly lit, since NiteCap has more levels than macOS has parts.
struct SegmentedBar: View {
    let fraction: Double
    var parts = 16
    var gap = 0.0
    var body: some View {
        Canvas { context, size in
            let width = (size.width - gap * Double(parts - 1)) / Double(parts)
            for i in 0..<parts {
                let x = Double(i) * (width + gap)
                context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(.primary.opacity(0.2)))
                let lit = min(max(fraction * Double(parts) - Double(i), 0), 1)
                if lit > 0 { context.fill(Path(CGRect(x: x, y: 0, width: width * lit, height: size.height)), with: .color(.primary.opacity(0.95))) }
            }
        }
    }
}
