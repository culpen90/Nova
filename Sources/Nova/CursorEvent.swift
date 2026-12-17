import AppKit
import NovaCore

/// Construct only the two kinds of pointer input that need a window event.
/// Desktop validates the AX target and retains responsibility for checking
/// focus, cancellation and lock state immediately before posting to the same
/// PID. Clicks use a named AX press instead. There is no global event path.
@MainActor
enum CursorEvent {
    /// Build a window-addressed movement or wheel event without posting it. postToPid alone
    /// bypasses normal WindowServer routing. A plain CG scroll with a global
    /// location arrives at AppKit with window number zero, so no view receives
    /// it. The disposable ScrollProbe checks receipt at an off-center location.
    ///
    /// Query only the window under the verified tip. Check its owner again before
    /// using the bounds, which are in top-left Quartz points. No screen image is
    /// captured. A missing or foreign window must never get a global fallback.
    static func make(_ action: Action, at tip: CGPoint, height: CGFloat, pid: pid_t) throws -> CGEvent {
        guard action.verb == .hover || action.verb == .scroll else {
            throw NovaError("Unsupported cursor event.")
        }
        let number = NSWindow.windowNumber(at: tip, belowWindowWithWindowNumber: 0)
        guard let id = CGWindowID(exactly: number), id != kCGNullWindowID,
              let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let info = windows.first, info[kCGWindowOwnerPID as String] as? pid_t == pid,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              frame.flipped(primaryHeight: height).containsHotspot(tip) else {
            throw NovaError("I couldn’t verify the window under Nova’s cursor.")
        }

        // AppKit has no wheel initializer with a destination window. Both event
        // types can use the address from an unsent mouse-moved event.
        // A foreign window has no local NSWindow in Nova. AppKit flips y about
        // the primary display when bridging to CG, so pre-flip the window-local
        // top-left offset. Assigning event.location afterward discards it.
        let offsetY = (height - tip.y) - frame.minY
        let local = CGPoint(x: tip.x - frame.minX, y: height - offsetY)
        guard let event = NSEvent.mouseEvent(with: .mouseMoved, location: local, modifierFlags: [],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: number,
                                             context: nil, eventNumber: 0, clickCount: 0, pressure: 0)?.cgEvent else {
            throw NovaError("Couldn’t create the cursor event.")
        }
        event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(id))
        event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(id))
        if action.verb == .hover { return event }

        let direction = action.value
        let vertical: Int32 = direction == "up" ? 6 : direction == "down" ? -6 : 0
        let horizontal: Int32 = direction == "left" ? 6 : direction == "right" ? -6 : 0
        guard let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                  wheel1: vertical, wheel2: horizontal, wheel3: 0) else {
            throw NovaError("Couldn’t scroll.")
        }
        event.type = .scrollWheel
        // Carry all three representations so views using line, fixed-point or
        // pixel deltas agree with the system's conversion of a six-line step.
        for field: CGEventField in [.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                                    .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
                                    .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] {
            event.setDoubleValueField(field, value: wheel.getDoubleValueField(field))
        }
        return event
    }
}
