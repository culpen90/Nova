import Carbon
import Foundation

/// Register only the five shortcuts. No global keyboard event listener.
@MainActor
final class Shortcuts {
    private var keys = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    var action: ((UInt32) -> Void)?
    func register() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey) == noErr,
                  hotKey.signature == 0x4e4f5641 else { return OSStatus(eventNotHandledErr) }
            let shortcuts = Unmanaged<Shortcuts>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { shortcuts.action?(hotKey.id) }
            return noErr
        }, 1, &spec, context, &handler)
        guard result == noErr else { return false }
        for (index, code) in [kVK_ANSI_N, kVK_Space, kVK_ANSI_D, kVK_ANSI_Period, kVK_ANSI_K].enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x4e4f5641, id: UInt32(index))
            if RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                keys.append(ref)
            }
        }
        return keys.count == 5
    }
    func unregister() {
        keys.forEach { UnregisterEventHotKey($0) }
        keys = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
