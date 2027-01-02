import AppKit

/// The menu bar icon: the Option symbol as a sleeping face, in a nightcap. Same shapes as Resources/menu-icon.svg,
/// on an 18 point grid with edges on half or quarter points, so it stays sharp.
enum MenuIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            draw()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "NiteCap"
        return image
    }()

    /// The icon on a lit capsule this big. The face stays where it was.
    static func lit(_ size: NSSize) -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor.black.withAlphaComponent(0.2).set()
            NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
            let move = NSAffineTransform()
            move.translateX(by: (rect.width - 18) / 2, yBy: (rect.height - 18) / 2)
            move.concat()
            draw()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "NiteCap"
        return image
    }

    private static func draw() {
        NSColor.black.set()
        let cap = polygon([(2.25, 4.75), (5.9, 0.75), (10.9, 0.75), (16.75, 4.4), (16.75, 7.5), (15.25, 7.5), (15.25, 5.25), (14.4, 4.75)])
        cap.close()
        cap.fill()
        NSBezierPath(rect: NSRect(x: 0.75, y: 5.5, width: 13.25, height: 1.5)).fill()
        NSBezierPath(roundedRect: NSRect(x: 14.5, y: 7, width: 3, height: 3), xRadius: 0.75, yRadius: 0.75).fill()
        for line in [[(0.75, 9.5), (5.2, 9.5), (9.3, 16.25), (14, 16.25)], [(9, 9.5), (14, 9.5)]] {
            let path = polygon(line)
            path.lineWidth = 1.5
            path.lineJoinStyle = .miter
            path.stroke()
        }
    }

    private static func polygon(_ points: [(Double, Double)]) -> NSBezierPath {
        let path = NSBezierPath()
        for (i, p) in points.enumerated() {
            if i == 0 { path.move(to: NSPoint(x: p.0, y: p.1)) } else { path.line(to: NSPoint(x: p.0, y: p.1)) }
        }
        return path
    }
}
