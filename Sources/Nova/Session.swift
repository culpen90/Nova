import CoreGraphics
import Foundation
import NovaCore

enum DesktopSession {
    static var unlocked: Bool {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return available(console: info[kCGSessionOnConsoleKey as String] as? Bool,
                         loggedIn: info[kCGSessionLoginDoneKey as String] as? Bool,
                         locked: info["CGSSessionScreenIsLocked"] as? Bool)
    }

    static func available(console: Bool?, loggedIn: Bool?, locked: Bool?) -> Bool {
        console == true && loggedIn == true && locked != true
    }

    static func requireUnlocked() throws {
        guard unlocked else { throw NovaError("Desktop controls are paused while this Mac is locked.") }
    }
}
