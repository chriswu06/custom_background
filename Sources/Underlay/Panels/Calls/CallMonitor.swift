import AppKit
import ApplicationServices
import CoreAudio
import UnderlayCore

/// Follows the call that was started here, keeps the app that makes it out of sight, and offers what that app's window offers.
@MainActor @Observable
final class CallMonitor {
    static let shared = CallMonitor()

    private(set) var call: CallProgress?
    /// Nil if FaceTime doesn't offer it right now.
    private(set) var isMuted: Bool?
    private(set) var canHangUp = false

    /// Phone makes phone and audio calls since macOS 26, FaceTime the others.
    nonisolated static let apps = ["com.apple.FaceTime", "com.apple.mobilephone"]
    nonisolated private static let carrier = "com.apple.avconferenced"

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var wantsWindow = false
    @ObservationIgnored private var comeBack: () -> Void = {}
    @ObservationIgnored private var lastFront: NSRunningApplication?
    @ObservationIgnored private var looks = 0

    /// `comeBack` shows the panel again once the call is placed. Until then the app may ask the user something.
    func follow(_ title: String, _ kind: Call.Kind, comeBack: @escaping () -> Void) {
        guard #available(macOS 14.2, *) else { return }
        loop?.cancel()
        call = CallProgress(title: title, kind: kind, now: .now)
        wantsWindow = false
        isMuted = nil
        canHangUp = false
        lastFront = nil
        looks = 0
        self.comeBack = comeBack
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                let sound = await Task.detached { Self.listen() }.value
                guard !Task.isCancelled, let self, await look(sound) else { return }
            }
        }
    }

    /// False if that was all.
    private func look(_ sound: CallProgress.Sound) async -> Bool {
        guard var call else { return false }
        let before = call
        call.hear(sound, now: .now)
        guard !call.isOver(now: .now) else {
            self.call = nil
            return false
        }
        if call != before { self.call = call }
        if call.isPlaced {
            if !before.isPlaced {
                hide(then: comeBack)
            } else if Date.now < hidesUntil(call) {
                hide(then: goBack)
            }
            rememberFront()
            // Looking through another app's window takes time, so not at every look.
            if looks % 4 == 0 {
                let controls = await Task.detached { CallControls.find() }.value
                isMuted = controls.isMuted
                canHangUp = controls.canHangUp
            }
            looks += 1
        } else {
            isMuted = nil
            canHangUp = false
        }
        return true
    }

    private var running: [NSRunningApplication] { Self.apps.flatMap(NSRunningApplication.runningApplications) }

    /// The app comes to the front again when someone answers. Later it is the user who brings it there.
    private func hidesUntil(_ call: CallProgress) -> Date {
        if case .connected(let start) = call.phase { start.addingTimeInterval(5) } else { .distantFuture }
    }

    private func hide(then goBack: () -> Void) {
        guard !wantsWindow else { return }
        let tookOver = Self.apps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
        for app in running where app.isActive || !app.isHidden { app.hide() }
        if tookOver { goBack() }
    }

    private func rememberFront() {
        guard let front = NSWorkspace.shared.frontmostApplication, !Self.apps.contains(front.bundleIdentifier ?? "") else { return }
        lastFront = front
    }

    /// To where the user was when the app came to the front.
    private func goBack() {
        if let lastFront, lastFront != .current, !lastFront.isTerminated { lastFront.activate() } else { comeBack() }
    }

    /// For the picture, and for everything that isn't offered here.
    func showWindow() {
        wantsWindow = true
        for app in running where app.activationPolicy == .regular {
            app.unhide()
            app.activate()
        }
    }

    func hangUp() { Task { await Task.detached { CallControls.press(.hangUp) }.value } }
    func toggleMute() { Task { await Task.detached { CallControls.press(.mute) }.value } }

    // MARK: Listening

    /// Which programs use the sound, not what is heard. This needs no permission.
    nonisolated private static func listen() -> CallProgress.Sound {
        guard #available(macOS 14.2, *) else { return .init(isRinging: false, isTalking: false) }
        var active: [String: (input: Bool, output: Bool)] = [:]
        for process in processes() {
            let name = string(process, kAudioProcessPropertyBundleID)
            guard name == carrier || apps.contains(name) else { continue }
            active[name] = (flag(process, kAudioProcessPropertyIsRunningInput), flag(process, kAudioProcessPropertyIsRunningOutput))
        }
        return .init(isRinging: apps.contains { active[$0]?.output == true }, isTalking: active[carrier].map { $0.input || $0.output } ?? false)
    }

    nonisolated private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    @available(macOS 14.2, *)
    nonisolated private static func processes() -> [AudioObjectID] {
        var place = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &place, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &place, 0, nil, &size, &list) == noErr else { return [] }
        return Array(list.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    nonisolated private static func flag(_ process: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var place = address(selector), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &place, 0, nil, &size, &value) == noErr && value != 0
    }

    nonisolated private static func string(_ process: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
        var place = address(selector), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let result = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(process, &place, 0, nil, &size, $0) }
        return result == noErr ? value?.takeRetainedValue() as String? ?? "" : ""
    }
}

/// The buttons and commands for the call in FaceTime or Phone, through Accessibility. Their window has them only at times, the menus
/// perhaps always; what isn't there isn't offered. Each call waits for the app, so never on the main thread.
private enum CallControls {
    enum Command { case mute, hangUp }

    static func find() -> (isMuted: Bool?, canHangUp: Bool) {
        guard AXIsProcessTrusted() else { return (nil, false) }
        let mute = element(.mute)
        return (mute.map { $0.isMuted }, element(.hangUp) != nil)
    }

    static func press(_ command: Command) {
        guard AXIsProcessTrusted(), let found = element(command) else { return }
        AXUIElementPerformAction(found.element, kAXPressAction as CFString)
    }

    private static func element(_ command: Command) -> (element: AXUIElement, isMuted: Bool)? {
        for app in CallMonitor.apps.flatMap(NSRunningApplication.runningApplications) {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            for window in value(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                if let button = first(in: window, where: { string($0, kAXIdentifierAttribute) == (command == .mute ? "toggleMicMenuButton" : "leaveButton") }) {
                    return (button, isOff(button))
                }
            }
            guard let bar = value(root, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
            let names: Set = command == .mute ? ["Mute", "Unmute"] : ["End Call", "Leave Call", "End FaceTime"]
            if let item = first(in: bar as! AXUIElement, where: {
                string($0, kAXRoleAttribute) == kAXMenuItemRole && names.contains(string($0, kAXTitleAttribute)) && value($0, kAXEnabledAttribute) as? Bool == true
            }) {
                return (item, string(item, kAXTitleAttribute) == "Unmute" || !string(item, kAXMenuItemMarkCharAttribute).isEmpty)
            }
        }
        return nil
    }

    /// The switch is on while the microphone is.
    private static func isOff(_ button: AXUIElement) -> Bool {
        switch value(button, kAXValueAttribute) {
        case let text as String: text == "0"
        case let number as NSNumber: number == 0
        default: false
        }
    }

    private static func first(in element: AXUIElement, depth: Int = 0, where fits: (AXUIElement) -> Bool) -> AXUIElement? {
        if fits(element) { return element }
        guard depth < 25 else { return nil }
        for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            if let found = first(in: child, depth: depth + 1, where: fits) { return found }
        }
        return nil
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func string(_ element: AXUIElement, _ name: String) -> String { value(element, name) as? String ?? "" }
}
