import Carbon.HIToolbox
import UnderlayCore

/// A global shortcut, via Carbon `RegisterEventHotKey`. Carbon delivers
/// hot-key events on the main thread. Lives as long as the app.
@MainActor
final class HotKey {
    private static let signature = OSType(0x554E4452) // 'UNDR'
    private static var lastID: UInt32 = 0

    private var key: EventHotKeyRef?
    private let keyID: UInt32
    private let handler: () -> Void
    private let onRelease: () -> Void
    private(set) var shortcut: Shortcut
    /// False while paused, and when macOS refused the key (for example because another app owns it).
    var isRegistered: Bool { key != nil }

    /// `onRelease` is called when the key goes up.
    init(_ shortcut: Shortcut, onRelease: @escaping () -> Void = {}, handler: @escaping () -> Void) {
        self.shortcut = shortcut
        self.handler = handler
        self.onRelease = onRelease
        Self.lastID += 1
        keyID = Self.lastID
        let specs = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == HotKey.signature else { return OSStatus(eventNotHandledErr) }
            let isPress = GetEventKind(event) == UInt32(kEventHotKeyPressed), pressed = id.id
            return MainActor.assumeIsolated {
                let key = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
                // Every shortcut has a handler of its own, and macOS asks the next one.
                guard key.keyID == pressed else { return OSStatus(eventNotHandledErr) }
                if isPress { key.handler() } else { key.onRelease() }
                return noErr
            }
        }, specs.count, specs, Unmanaged.passRetained(self).toOpaque(), nil)
        guard status == noErr else {
            NSLog("Underlay: InstallEventHandler failed (OSStatus %d)", status)
            return
        }
        resume()
    }

    func use(_ shortcut: Shortcut) {
        pause()
        self.shortcut = shortcut
        resume()
    }

    /// Lets the keys through, so that a new shortcut can be recorded.
    func pause() {
        if let key { UnregisterEventHotKey(key) }
        key = nil
    }

    func resume() {
        guard key == nil else { return }
        let id = EventHotKeyID(signature: Self.signature, id: keyID)
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.modifiers.carbonFlags, id,
                                         GetApplicationEventTarget(), 0, &key)
        if status != noErr {
            NSLog("Underlay: RegisterEventHotKey failed (OSStatus %d); the shortcut may be taken", status)
            key = nil
        }
    }

    /// Whether macOS itself uses these keys, such as ⌘Space.
    static func isUsedByMacOS(_ shortcut: Shortcut) -> Bool {
        // Arrow keys carry the fn flag, so the list's "fn ←" entries would match a plain arrow.
        if shortcut.modifiers.isEmpty, (kVK_LeftArrow...kVK_UpArrow).contains(Int(shortcut.keyCode)) { return false }
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        let mask = UInt32(cmdKey | optionKey | controlKey | shiftKey)
        return keys.contains { key in
            guard key[kHISymbolicHotKeyEnabled] as? Bool == true, let code = key[kHISymbolicHotKeyCode] as? Int,
                  let modifiers = key[kHISymbolicHotKeyModifiers] as? Int else { return false }
            return code == Int(shortcut.keyCode)
                && UInt32(truncatingIfNeeded: modifiers) & mask == shortcut.modifiers.carbonFlags
        }
    }
}

extension Shortcut.Modifiers {
    var carbonFlags: UInt32 {
        var flags = 0
        if contains(.control) { flags |= controlKey }
        if contains(.option) { flags |= optionKey }
        if contains(.shift) { flags |= shiftKey }
        if contains(.command) { flags |= cmdKey }
        return UInt32(flags)
    }
}
