import AppKit
import ApplicationServices
import NovaCore

struct AccessibleItem {
    let element: AXUIElement
    let name: String
    let frame: CGRect
    let pressable: Bool
}

enum AX {
    static var trusted: Bool { AXIsProcessTrusted() }
    static func permission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func root(_ pid: pid_t) throws -> AXUIElement {
        guard pid == getpid() || trusted else {
            throw NovaError("Allow Nova in System Settings → Privacy & Security → Accessibility, then try again.")
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.35)
        return app
    }

    static func read(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    static func element(_ parent: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = read(parent, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func set(_ element: AXUIElement, _ key: String, _ value: CFTypeRef) throws {
        guard AXUIElementSetAttributeValue(element, key as CFString, value) == .success else {
            throw NovaError("This app doesn’t allow that change.")
        }
    }

    static func frame(_ element: AXUIElement, height: CGFloat) -> CGRect? {
        guard let pos = read(element, kAXPositionAttribute), CFGetTypeID(pos) == AXValueGetTypeID(),
              let size = read(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        var s = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &p),
              AXValueGetValue(size as! AXValue, .cgSize, &s), s.width > 0, s.height > 0 else { return nil }
        return CGRect(origin: p, size: s).flipped(primaryHeight: height)
    }

    static func window(_ root: AXUIElement) throws -> AXUIElement {
        guard let win = element(root, kAXFocusedWindowAttribute) ?? element(root, kAXMainWindowAttribute) else {
            throw NovaError("There’s no active window in that app.")
        }
        return win
    }

    static func secure(_ element: AXUIElement) -> Bool {
        let role = read(element, kAXSubroleAttribute) as? String ?? ""
        return role == kAXSecureTextFieldSubrole || role.lowercased().contains("secure")
            || (read(element, "AXProtectedContent") as? Bool == true)
    }

    static func field(_ root: AXUIElement) throws -> AXUIElement {
        guard let focus = element(root, kAXFocusedUIElementAttribute), !secure(focus) else {
            throw NovaError("Choose a non-password text field in the target app first.")
        }
        return focus
    }

    static func selectedText(_ root: AXUIElement) throws -> String {
        guard let text = read(try field(root), kAXSelectedTextAttribute) as? String, !text.trimmed.isEmpty else {
            throw NovaError("No readable selection. Select some text in the app first.")
        }
        guard text.count <= 5000 else { throw NovaError("Select a shorter passage of up to 5,000 characters.") }
        return text
    }

    static func type(_ text: String, into root: AXUIElement) throws {
        let focus = try field(root)
        guard let role = read(focus, kAXRoleAttribute) as? String,
              [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) else {
            throw NovaError("Place the insertion point in an editable text field first.")
        }
        try set(focus, kAXSelectedTextAttribute, text as CFString)
    }

    static func items(in root: AXUIElement, height: CGFloat, includeMenu: Bool = true) throws -> [AccessibleItem] {
        let win = try? window(root)
        let bounds = win.flatMap { frame($0, height: height) }
        var queue = [AXUIElement]()
        if let win { queue.append(win) }
        let menu = includeMenu ? element(root, kAXMenuBarAttribute) : nil
        if let menu { queue.append(menu) }
        guard !queue.isEmpty else { throw NovaError("No accessible window was found.") }
        var results = [AccessibleItem]()
        var seen = Set<CFHashCode>()
        let deadline = ProcessInfo.processInfo.systemUptime + 2.0
        var index = 0
        while index < queue.count && index < 650 && ProcessInfo.processInfo.systemUptime < deadline {
            try Task.checkCancellation()
            let item = queue[index]
            index += 1
            guard seen.insert(CFHash(item)).inserted,
                  let role = read(item, kAXRoleAttribute) as? String, role != kAXMenuRole, !secure(item) else { continue }
            if let children = read(item, kAXChildrenAttribute) as? [AXUIElement], queue.count < 700 {
                queue.append(contentsOf: children.prefix(700 - queue.count))
            }
            guard role != kAXWindowRole, role != kAXMenuBarRole, role != kAXWebAreaRoleName else { continue }
            var name = ""
            for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute] {
                if let label = read(item, key) as? String, !label.trimmed.isEmpty {
                    name = label.trimmed
                    break
                }
            }
            if name.isEmpty && role == kAXStaticTextRole { name = (read(item, kAXValueAttribute) as? String ?? "").trimmed }
            guard !name.isEmpty, name.count < 160, let f = frame(item, height: height),
                  role == kAXMenuBarItemRole || bounds?.intersects(f) != false else { continue }
            var actions: CFArray?
            AXUIElementCopyActionNames(item, &actions)
            let press = (actions as? [String])?.contains(kAXPressAction) == true
            results.append(AccessibleItem(element: item, name: name, frame: f, pressable: press))
        }
        return results
    }

    static func match(_ name: String, in items: [AccessibleItem], click: Bool) throws -> AccessibleItem? {
        // Keep punctuation meaningful for real clicks (for example “+” and “−”).
        func keyFor(_ label: String) -> String {
            if click || label.comparableName.isEmpty {
                return label.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
            return label.comparableName
        }
        let key = keyFor(name)
        guard !key.isEmpty else { return nil }
        let choices = items.filter { !click || $0.pressable }
        var matches = choices.filter { keyFor($0.name) == key }
        if matches.isEmpty && !click && key.count >= 3 {
            matches = choices.filter { $0.name.comparableName.contains(key) }
        }
        guard let first = matches.first else { return nil }
        if matches.count > 1 && (click || matches.contains { !$0.frame.intersects(first.frame) }) {
            throw NovaError("There’s more than one match for “\(name)”. Try a more specific label.")
        }
        return first
    }

    /// Check what is actually under Nova's tip in the current desktop stacking
    /// order. The point is in global AppKit units. AX uses a downward y axis
    /// measured from the top of the primary display, including on other displays.
    ///
    /// For presses and hovers the expected element is a freshly matched, unique control.
    /// For scrolling it is the focused window. A child such as a button's text
    /// can be the hit, but a different app, secure child, unrelated window or
    /// missing parent must never redirect the operation. Bound traversal even if
    /// a buggy app reports a cycle. A hit can only veto an already chosen target,
    /// never supply a new press target from a coordinate or from OCR.
    static func verifyHit(at point: CGPoint, height: CGFloat, pid: pid_t, expected: AXUIElement) throws {
        var hit: AXUIElement?
        let system = AXUIElementCreateSystemWide()
        let result = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(height - point.y), &hit)
        guard trusted, result == .success, var current = hit else {
            throw NovaError("I couldn’t verify what’s under Nova’s cursor. Make sure the target is visible.")
        }
        for _ in 0..<24 {
            try Task.checkCancellation()
            var owner: pid_t = 0
            guard AXUIElementGetPid(current, &owner) == .success, owner == pid, !secure(current) else { break }
            if CFEqual(current, expected) { return }
            guard let parent = element(current, kAXParentAttribute) else { break }
            current = parent
        }
        throw NovaError("The target is covered, protected or has moved. Check the window and try again.")
    }

    /// Perform exactly one press on the verified element. Desktop checks focus
    /// immediately before calling, so do not insert more remote queries here.
    /// Never retry as a raw mouse event, even on timeout. The first request may
    /// have taken effect before the app stopped responding.
    static func click(_ item: AccessibleItem) throws {
        guard item.pressable, AXUIElementPerformAction(item.element, kAXPressAction as CFString) == .success else {
            throw NovaError("The control couldn’t be pressed.")
        }
    }

    static func arrange(_ root: AXUIElement, mode: String, screens: [(CGRect, CGRect)], height: CGFloat) throws {
        let win = try window(root)
        if mode == "minimize" { try set(win, kAXMinimizedAttribute, kCFBooleanTrue); return }
        guard let f = frame(win, height: height),
              let visible = screens.first(where: { $0.0.contains(f.centerPoint) })?.1 ?? screens.first?.1 else {
            throw NovaError("Couldn’t determine the window position.")
        }
        var dest = visible
        if mode == "center" {
            dest.size = f.size
            dest.origin = CGPoint(x: visible.midX - f.width / 2, y: visible.midY - f.height / 2)
        } else if mode == "left" || mode == "right" {
            dest.size.width = (visible.width / 2).rounded(.down)
            if mode == "right" { dest.origin.x = visible.maxX - dest.width }
        }
        var position = dest.flipped(primaryHeight: height).origin
        var size = dest.size
        if mode != "center", let value = AXValueCreate(.cgSize, &size) { try set(win, kAXSizeAttribute, value) }
        if let value = AXValueCreate(.cgPoint, &position) { try set(win, kAXPositionAttribute, value) }
    }

    private static let kAXWebAreaRoleName = "AXWebArea"
}
