import AppKit
import NovaCore

/// Nova's pointer lives in a tiny click-through panel, separate from the full-screen
/// drawing layers. Moving this view never changes NSCursor, the user's mouse location,
/// or the owning app's first responder. Desktop uses the *tip* for input, independent
/// of how much space the name tag needs. See CursorTests for edge and rendering checks.
@MainActor
final class CursorView: NSView {
    /// The panel is large enough for the pointer, its tag, the press ring and shadow.
    /// All dimensions are logical screen points. AppKit supplies Retina backing pixels.
    static let size = CGSize(width: 108, height: 84)

    /// Tip in local bottom-left coordinates, recomputed after AppKit positions the
    /// panel so window rounding never offsets the hotspot on a fractional AX frame.
    private(set) var tip = CGPoint.zero

    /// Reflect both arrow and tag into available space near a right or bottom edge.
    /// The lettering itself always stays upright.
    private var facesLeft = false
    /// A bottom-edge destination needs the arrow body above the tip.
    private var facesUp = false

    /// Only a completed AX press or dispatched wheel event gets input feedback.
    /// Overlay resets this flag on a timer or when starting the next move.
    var pressed = false { didSet { needsDisplay = true } }

    /// Return the panel origin for a desired center in global AppKit points.
    /// Clamp the window instead of shifting the requested point. This keeps the tag
    /// visible at (0, 0) and works on displays with negative origins.
    static func origin(for point: CGPoint, on screen: CGRect) -> CGPoint {
        CGPoint(x: max(screen.minX, min(point.x - size.width / 2, screen.maxX - size.width)),
                y: max(screen.minY, min(point.y - size.height / 2, screen.maxY - size.height)))
    }

    /// Position an already hosted view. Bias the panel center toward the tag and
    /// leave room around the tip for input feedback. Near the edges the body and
    /// tag face inward. An unattached view cannot display a move.
    func place(at point: CGPoint, on screen: CGRect) {
        guard let window else { return }
        let left = point.x > screen.maxX - 80
        let up = point.y < screen.minY + 52
        let center = CGPoint(x: point.x + (left ? -30 : 30), y: point.y + (up ? 16 : -16))
        window.setFrameOrigin(Self.origin(for: center, on: screen))
        tip = window.convertPoint(fromScreen: point)
        facesLeft = left
        facesUp = up
        needsDisplay = true
    }

    /// Paint an outlined arrow in Nova's iris palette and a compact high-contrast
    /// name tag. The two rims keep the point legible on light and dark backgrounds.
    /// Reflect offsets around the tip so switching edges cannot alter input geometry.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        let x: CGFloat = facesLeft ? -1 : 1
        let y: CGFloat = facesUp ? 1 : -1
        let iris = NSColor(srgbRed: 0.30, green: 0.26, blue: 0.84, alpha: 1)
        let accent = NSColor(srgbRed: 0.08, green: 0.80, blue: 0.71, alpha: 1)
        if pressed {
            let ring = NSBezierPath(ovalIn: CGRect(x: tip.x - 16, y: tip.y - 16, width: 32, height: 32))
            accent.withAlphaComponent(0.24).setFill()
            ring.fill()
            ring.lineWidth = 2.5
            accent.setStroke()
            ring.stroke()
        }

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.34)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = CGSize(width: 0, height: -1.5)
        shadow.set()

        let badge = CGRect(x: tip.x + (facesLeft ? -69 : 18), y: tip.y + (facesUp ? 21 : -43),
                           width: 51, height: 22)
        let tag = NSBezierPath(roundedRect: badge, xRadius: 11, yRadius: 11)
        iris.setFill()
        tag.fill()
        let arrow = NSBezierPath()
        arrow.lineJoinStyle = .round
        arrow.move(to: tip)
        let scale: CGFloat = pressed ? 0.90 : 1
        for (dx, dy): (CGFloat, CGFloat) in [(4, 23), (9.5, 17), (14, 25), (18, 22.5), (13.5, 15), (22, 14)] {
            arrow.line(to: CGPoint(x: tip.x + dx * x * scale, y: tip.y + dy * y * scale))
        }
        arrow.close()
        arrow.lineWidth = 4.5
        NSColor.black.withAlphaComponent(0.28).setStroke()
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.setStroke()
        tag.lineWidth = 1.25
        tag.stroke()
        arrow.lineWidth = 3.5
        arrow.stroke()
        (pressed ? accent : iris).setFill()
        arrow.fill()

        let label: NSString = "Nova"
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                                                    .foregroundColor: NSColor.white]
        let size = label.size(withAttributes: style)
        label.draw(at: CGPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2), withAttributes: style)
    }
}
