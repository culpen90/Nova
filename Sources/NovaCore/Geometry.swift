import CoreGraphics
import Foundation

public extension CGRect {
    var centerPoint: CGPoint { CGPoint(x: midX, y: midY) }
    /// Test a global AppKit point using the top-left convention of Landmark and
    /// Accessibility. Include the top edge and exclude the bottom, unlike the
    /// usual CGRect.contains behavior. Adjacent screens then agree about which
    /// one owns y == 0 in a user's display-relative coordinate pair.
    func containsHotspot(_ point: CGPoint) -> Bool {
        point.x >= minX && point.x < maxX && point.y <= maxY && point.y > minY
    }
    /// AX uses the upper-left of the primary screen, AppKit its lower-left.
    func flipped(primaryHeight: CGFloat) -> CGRect {
        CGRect(x: minX, y: primaryHeight - maxY, width: width, height: height)
    }
}

public enum Landmark {
    /// Screen points are relative to the top left of the display under the pointer.
    public static func position(_ name: String, on screen: CGRect, cursor: CGPoint) throws -> CGRect? {
        let target = Intent.cleanTarget(name.lowercased()).removing(#" corner$"#)
            .replacingOccurrences(of: "-", with: " ")
        if ["cursor", "mouse", "pointer", "mouse pointer", "mouse cursor", "here"].contains(target) {
            return CGRect(x: cursor.x - 12, y: cursor.y - 12, width: 24, height: 24)
        }
        let inset: CGFloat = 32
        let x = screen.minX + inset, y = screen.minY + inset
        let r = screen.maxX - inset, t = screen.maxY - inset
        let positions: [String: (CGFloat, CGFloat)] = [
            "left": (x, screen.midY), "right": (r, screen.midY), "top": (screen.midX, t),
            "bottom": (screen.midX, y), "middle": (screen.midX, screen.midY),
            "center": (screen.midX, screen.midY), "centre": (screen.midX, screen.midY),
            "top left": (x,t), "top right": (r,t), "bottom left": (x,y), "bottom right": (r,y),
            "top center": (screen.midX,t), "bottom center": (screen.midX,y)
        ]
        var point: CGPoint
        if let (a,b) = positions[target.replacingOccurrences(of: "upper", with: "top")
            .replacingOccurrences(of: "lower", with: "bottom")] {
            point = CGPoint(x: a, y: b)
        } else if let pair = name.captures(#"^(?:at )?[( ]*(\d{1,6})[, ]+(\d{1,6})[) ]*$"#),
                  let a = Double(pair[0]), let b = Double(pair[1]) {
            guard a < screen.width, b < screen.height else { throw NovaError("That point is outside this display.") }
            point = CGPoint(x: screen.minX + a, y: screen.maxY - b)
        } else { return nil }
        return CGRect(x: point.x - 14, y: point.y - 14, width: 28, height: 28)
    }

    public static func arrowStart(for target: CGRect, on screen: CGRect) -> CGPoint {
        let direction: CGFloat = target.midX < screen.midX ? 1 : -1
        let vertical: CGFloat = target.midY < screen.midY ? 1 : -1
        let startX = target.midX + direction * (target.width / 2 + 94)
        let startY = target.midY + vertical * (target.height / 2 + 67)
        return CGPoint(x: max(screen.minX + 20, min(screen.maxX - 20, startX)),
                       y: max(screen.minY + 20, min(screen.maxY - 20, startY)))
    }
}
