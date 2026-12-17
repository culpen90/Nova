import AppKit
import SwiftUI
import NovaCore

enum Mark {
    case path([CGPoint], arrow: Bool)
    case outline(CGRect, circle: Bool)
    case underline(CGRect)

    static func pointer(_ rect: CGRect, screen: CGRect) -> [Mark] {
        let a = Landmark.arrowStart(for: rect, on: screen)
        let b = rect.centerPoint
        let dx = a.x - b.x, dy = a.y - b.y
        let ratio = min((rect.width / 2 + 9) / max(abs(dx), 1), (rect.height / 2 + 9) / max(abs(dy), 1))
        let end = CGPoint(x: b.x + dx * ratio, y: b.y + dy * ratio)
        return [.outline(rect.insetBy(dx: -4, dy: -4), circle: false), .path([a, end], arrow: true)]
    }

    var bounds: CGRect {
        switch self {
        case .path(let points, _):
            return points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: CGSize(width: 1, height: 1))) }
        case .outline(let rect, _), .underline(let rect): return rect
        }
    }

    func draw(at origin: CGPoint) {
        func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - origin.x, y: p.y - origin.y) }
        let path = NSBezierPath()
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        switch self {
        case .path(let points, let arrow):
            guard let start = points.first, let end = points.last else { return }
            path.move(to: local(start))
            for point in points.dropFirst() { path.line(to: local(point)) }
            if arrow, points.count >= 2 {
                let prev = points[points.count - 2]
                let angle = atan2(prev.y - end.y, prev.x - end.x)
                for theta in [angle - 0.48, angle + 0.48] {
                    path.move(to: local(end))
                    path.line(to: local(CGPoint(x: end.x + 17 * cos(theta), y: end.y + 17 * sin(theta))))
                }
            }
        case .outline(let rect, let circle):
            let r = CGRect(origin: local(rect.origin), size: rect.size)
            if circle { path.appendOval(in: r) }
            else { path.appendRoundedRect(r, xRadius: 9, yRadius: 9) }
        case .underline(let rect):
            path.move(to: local(CGPoint(x: rect.minX, y: rect.minY - 4)))
            path.line(to: local(CGPoint(x: rect.maxX, y: rect.minY - 4)))
        }
        for (width, color) in [(8.0, NSColor.black.withAlphaComponent(0.48)),
                               (6.0, NSColor.white), (3.8, NSColor(srgbRed: 0.95, green: 0.22, blue: 0.12, alpha: 1))] {
            path.lineWidth = width
            color.setStroke()
            path.stroke()
        }
    }
}

@MainActor
final class InkView: NSView {
    var origin: CGPoint = .zero
    var marks: [Mark] = [] { didSet { needsDisplay = true } }
    var drawing = false
    var didFinish: ((Mark) -> Void)?
    var didExit: (() -> Void)?
    private var stroke: [CGPoint] = []
    override var acceptsFirstResponder: Bool { drawing }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { drawing }
    override func resetCursorRects() {
        if drawing { addCursorRect(bounds, cursor: .crosshair) }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        for mark in marks { mark.draw(at: origin) }
        if !stroke.isEmpty { Mark.path(stroke, arrow: false).draw(at: origin) }
        if drawing {
            // A nearly transparent fill lets the window receive clicks between strokes.
            NSColor.black.withAlphaComponent(0.012).setFill()
            bounds.fill()
            let label = "  Drawing     •     Esc to finish     ⌃⌥. to clear  " as NSString
            let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .medium),
                                                        .foregroundColor: NSColor.white]
            let size = label.size(withAttributes: style)
            let badge = CGRect(x: bounds.midX - size.width / 2 - 10, y: bounds.minY + 68,
                               width: size.width + 20, height: size.height + 18)
            NSColor(white: 0.08, alpha: 0.94).setFill()
            NSBezierPath(roundedRect: badge, xRadius: 18, yRadius: 18).fill()
            label.draw(at: CGPoint(x: badge.minX + 10, y: badge.minY + 9), withAttributes: style)
        }
    }
    override func mouseDown(with event: NSEvent) { stroke = [NSEvent.mouseLocation] }
    override func mouseDragged(with event: NSEvent) {
        guard drawing, !stroke.isEmpty, stroke.count < 12000 else { return }
        stroke.append(NSEvent.mouseLocation)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard drawing, !stroke.isEmpty else { return }
        if stroke.count > 1 { didFinish?(.path(stroke, arrow: false)) }
        stroke = []
        needsDisplay = true
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { didExit?() }
    }
}

struct AnswerCard: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "waveform")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(red: 0.50, green: 0.93, blue: 0.83))
                Text("Nova").font(.system(size: 13, weight: .semibold))
                Spacer()
                if text.count > 300 { Text("Full reply  ⌃⌥N").font(.caption) }
                Text("⌃⌥K  Dismiss").font(.system(size: 11)).foregroundStyle(.white.opacity(0.68))
            }
            Text(text).font(.system(size: 17, weight: .regular)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true).lineLimit(8)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .foregroundStyle(.white)
        .background(Color(red: 0.075, green: 0.095, blue: 0.145).opacity(0.965), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.19), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 12, y: 5).padding(16)
    }
}

private final class InkPanel: NSPanel {
    override var canBecomeKey: Bool { !ignoresMouseEvents }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class Overlay {
    private var panels = [InkPanel]()
    private var card: InkPanel?
    /// Identity of the current visual target. Replacing ink, beginning a cursor
    /// move or dismissing it invalidates any earlier conversational reference.
    private(set) var revision = UUID()
    /// Never make this panel key or accept input, even when pen mode is active.
    /// Reuse it between moves to avoid recreating a full display of ink per frame.
    private var cursorPanel: InkPanel?
    /// The last completed tip in global AppKit points. Hidden and in-flight
    /// pointers deliberately have no actionable position. Nothing goes to disk.
    private(set) var cursorPosition: CGPoint?
    /// Own the short input acknowledgment separately from the dismissal timer
    /// so a second move cannot flash the old press at a new address.
    private var feedback: Task<Void, Never>?
    private(set) var marks: [Mark] = [] { didSet { revision = UUID() } }
    private(set) var drawing = false
    private var marksTimer: Task<Void, Never>?
    private var cardTimer: Task<Void, Never>?
    var onDrawingChange: ((Bool) -> Void)?
    var seconds = 25
    /// Use the display under the person's mouse for new coordinates and
    /// replies. Match Landmark's edge convention when displays are stacked.
    static var display: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.containsHotspot(mouse) } ?? NSScreen.main
    }
    private func panel(_ frame: CGRect) -> InkPanel {
        let panel = InkPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.sharingType = .none
        panel.setFrame(frame, display: false)
        return panel
    }

    /// Place a reply away from drawings and the pointer, including the tag that
    /// extends beyond its tip. The cursor remains above the card if both ends
    /// of the display are busy. Neither panel can receive a user's click.
    func show(_ text: String) {
        hideText()
        guard let display = Self.display else { return }
        let area = display.visibleFrame
        let width = min(520, area.width - 24)
        let view = NSHostingView(rootView: AnswerCard(text: text).frame(width: width))
        let size = view.fittingSize
        var rect = CGRect(x: area.midX - width / 2, y: area.minY + 6, width: width, height: size.height)
        if marks.contains(where: { $0.bounds.intersects(rect) }) || cursorPanel?.frame.intersects(rect) == true {
            rect.origin.y = area.maxY - size.height - 6
        }
        let bubble = panel(rect)
        bubble.contentView = view
        bubble.orderFrontRegardless()
        cursorPanel?.orderFrontRegardless()
        card = bubble
        if seconds > 0 {
            cardTimer = Task { [weak self, seconds] in
                try? await Task.sleep(for: .seconds(max(seconds, min(text.count / 12, 60))))
                if !Task.isCancelled { self?.hideText() }
            }
        }
    }
    func hideText() {
        cardTimer?.cancel()
        card?.orderOut(nil)
        card = nil
    }

    /// Draw static marks with the existing 100-mark cap. The separate animated
    /// pointer stays in front of outlines and shares their expiry policy.
    func annotate(_ additions: [Mark], append: Bool) {
        if !append { marks = [] }
        marks = Array((marks + additions).suffix(100))
        render()
        cursorPanel?.orderFrontRegardless()
        scheduleClear()
    }

    /// Move Nova's own hotspot without synthesizing hardware motion. Start at the
    /// previous tip or the destination display's center. The screen's top and left
    /// edges are valid because (0, 0) is a supported top-left command coordinate.
    /// Do not interpolate through a gap between monitors. Reduce Motion jumps to
    /// the destination immediately, with the same checks as an animated move.
    ///
    /// The calling action owns this suspension. Stop, display changes, dismissal
    /// and newer moves must abort the old action before it can press or scroll.
    /// Pausing the normal expiry timer during travel avoids losing a fresh move
    /// just because an older annotation was due to disappear.
    func moveCursor(to point: CGPoint) async throws {
        try Task.checkCancellation()
        try DesktopSession.requireUnlocked()
        guard !drawing else { throw NovaError("Finish drawing with Esc before moving Nova’s cursor.") }
        guard let screen = NSScreen.screens.first(where: { $0.frame.containsHotspot(point) })?.frame else {
            throw NovaError("That position is outside the connected displays.")
        }
        let start = cursorPosition.flatMap { screen.containsHotspot($0) ? $0 : nil } ?? screen.centerPoint
        marksTimer?.cancel()
        feedback?.cancel()
        let move = UUID()
        revision = move
        cursorPosition = nil
        let window = cursorPanel ?? panel(CGRect(origin: .zero, size: CursorView.size))
        let pointer = window.contentView as? CursorView ?? CursorView(frame: CGRect(origin: .zero, size: CursorView.size))
        if pointer.window == nil { window.contentView = pointer }
        pointer.pressed = false
        cursorPanel = window
        // A canceled move must not tear down a newer cursor or restart a timer
        // after clear(). An interrupted move cannot supply a partial destination.
        defer {
            if revision == move {
                if cursorPosition == nil { hideCursor() }
                scheduleClear()
            }
        }
        let distance = hypot(point.x - start.x, point.y - start.y)
        if distance > 2 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let began = ProcessInfo.processInfo.systemUptime
            let duration = min(0.34, 0.12 + distance / 4500)
            pointer.place(at: start, on: screen)
            window.orderFrontRegardless()
            while true {
                try await Task.sleep(for: .milliseconds(16))
                guard revision == move else { throw NovaError("Nova’s cursor was dismissed. Try again.") }
                let t = (ProcessInfo.processInfo.systemUptime - began) / duration
                if t >= 1 { break }
                // Elapsed time, rather than frame count, bounds latency under load.
                let fraction = t * t * (3 - 2 * t)
                pointer.place(at: CGPoint(x: start.x + (point.x - start.x) * fraction,
                                          y: start.y + (point.y - start.y) * fraction), on: screen)
            }
        }
        try Task.checkCancellation()
        try DesktopSession.requireUnlocked()
        pointer.place(at: point, on: screen)
        window.orderFrontRegardless()
        cursorPosition = point
    }

    /// Briefly accent the tip after dispatch. Acknowledging a sent input cannot
    /// predict the receiving app's eventual response.
    func acknowledgeInput() {
        guard let pointer = cursorPanel?.contentView as? CursorView else { return }
        feedback?.cancel()
        pointer.pressed = true
        feedback = Task { [weak pointer] in
            try? await Task.sleep(for: .milliseconds(240))
            if !Task.isCancelled { pointer?.pressed = false }
        }
    }

    /// Invalidate the reference synchronously so an awaiting move cannot bring
    /// the cursor back. A cursor-only dismissal leaves drawings and timers intact.
    func hideCursor() {
        revision = UUID()
        feedback?.cancel()
        cursorPanel?.orderOut(nil)
        cursorPanel = nil
        cursorPosition = nil
    }

    /// The user's pen uses real mouse events. Retire Nova's independent pointer
    /// before enabling the full-display drawing panels, including via shortcut.
    func togglePen() {
        hideCursor()
        drawing.toggle()
        hideText()
        onDrawingChange?(drawing)
        render()
        scheduleClear()
    }
    func clear() {
        hideText()
        clearMarks()
    }
    /// Expiry and explicit clear share cleanup. Stop, lock, sleep and display
    /// reconfiguration all reach this path through Agent or AppDelegate.
    private func clearMarks() {
        marksTimer?.cancel()
        hideCursor()
        marks = []
        if drawing { drawing = false; onDrawingChange?(false) }
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
    }
    private func scheduleClear() {
        marksTimer?.cancel()
        if !drawing && seconds > 0 {
            marksTimer = Task { [weak self, seconds] in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self?.clearMarks() }
            }
        }
    }

    private func render() {
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        guard !marks.isEmpty || drawing else { return }
        for screen in NSScreen.screens {
            let layer = panel(screen.frame)
            let view = InkView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.origin = screen.frame.origin
            view.marks = marks
            view.drawing = drawing
            view.didFinish = { [weak self] mark in
                guard let self else { return }
                self.marks = Array((self.marks + [mark]).suffix(100))
                for panel in self.panels { (panel.contentView as? InkView)?.marks = self.marks }
            }
            view.didExit = { [weak self] in self?.togglePen() }
            layer.contentView = view
            layer.ignoresMouseEvents = !drawing
            layer.orderFrontRegardless()
            if drawing, screen == Self.display {
                layer.makeKey()
                layer.makeFirstResponder(view)
            }
            panels.append(layer)
        }
    }
}
