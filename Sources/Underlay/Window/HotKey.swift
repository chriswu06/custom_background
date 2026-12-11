import Carbon.HIToolbox

/// A global hot key via Carbon `RegisterEventHotKey`. Carbon delivers hot-key events on the main thread.
@MainActor
final class HotKey {
    private static let signature = OSType(0x554E4452) // 'UNDR'
    private static let keyID: UInt32 = 1

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    /// Retained for as long as the Carbon handler is installed, released in `unregister()`.
    private var retainedSelf: Unmanaged<HotKey>?
    let handler: () -> Void
    /// False when Carbon refused the handler or the key (for example another app owns the shortcut).
    private(set) var isRegistered = false

    init(keyCode: UInt32 = UInt32(kVK_ANSI_K), modifiers: UInt32 = UInt32(cmdKey | optionKey),
         handler: @escaping () -> Void) {
        self.handler = handler
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let retained = Unmanaged.passRetained(self)
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == HotKey.signature, id.id == HotKey.keyID else {
                return OSStatus(eventNotHandledErr)
            }
            MainActor.assumeIsolated {
                Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().handler()
            }
            return noErr
        }, 1, &spec, retained.toOpaque(), &handlerRef)
        guard installStatus == noErr else {
            NSLog("Underlay: InstallEventHandler failed (OSStatus %d)", installStatus)
            retained.release()
            return
        }
        let id = EventHotKeyID(signature: Self.signature, id: Self.keyID)
        let registerStatus = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registerStatus == noErr else {
            NSLog("Underlay: RegisterEventHotKey failed (OSStatus %d); the shortcut may be taken", registerStatus)
            RemoveEventHandler(handlerRef)
            handlerRef = nil
            retained.release()
            return
        }
        retainedSelf = retained
        isRegistered = true
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
        retainedSelf?.release()
        retainedSelf = nil
        isRegistered = false
    }
}
