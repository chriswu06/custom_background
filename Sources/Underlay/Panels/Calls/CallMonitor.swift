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
    /// End was pressed here and Underlay is making sure the call ended.
    private(set) var isEnding = false
    /// What the user has to do in FaceTime or Phone, when Underlay couldn't do it.
    private(set) var notice: String?
    /// The space the picture has in the Calls tab, in points. FaceTime's window is made this large.
    @ObservationIgnored var videoSpace: CGSize?

    /// Phone makes phone and audio calls since macOS 26, FaceTime the others.
    nonisolated static let apps = ["com.apple.FaceTime", "com.apple.mobilephone"]
    nonisolated private static let carrier = "com.apple.avconferenced"

    /// A FaceTime call that Underlay doesn't follow, such as one started in FaceTime itself.
    private(set) var hasOtherCall = false
    @ObservationIgnored private var others: Task<Void, Never>?

    /// Looks every two seconds, while the Calls tab is turned on, whether FaceTime carries a call that isn't followed here.
    func watchOthers(_ isOn: Bool) {
        others?.cancel()
        others = nil
        hasOtherCall = false
        guard isOn else { return }
        others = Task { [weak self] in
            while !Task.isCancelled {
                let sound = await Task.detached { Self.listen() }.value
                let faceTime = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.FaceTime").isEmpty
                guard let self else { return }
                let other = self.call == nil && faceTime && sound.isTalking
                if other != self.hasOtherCall { self.hasOtherCall = other }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Whether FaceTime's picture is wanted in the panel. macOS asks for a permission, so the user turns it on.
    var showsVideo = UserDefaults.standard.bool(forKey: "calls.showsVideo") { didSet { UserDefaults.standard.set(showsVideo, forKey: "calls.showsVideo") } }
    let mirror = CallMirror()

    /// What the panel does for a call.
    struct Stage {
        /// Lets the call's app be over Underlay, which stays in Front.
        let stepBack: () -> Void
        /// Underlay is in front again and has the keyboard.
        let comeBack: () -> Void
        /// Whether the panel is on screen.
        let isWatching: () -> Bool
    }

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var stage: Stage?
    @ObservationIgnored private var wantsWindow = false
    @ObservationIgnored private var back = CallReturn()
    @ObservationIgnored private var looks = 0
    /// Whether FaceTime or Phone has shown an End button for this call. When it goes away, so has the call.
    @ObservationIgnored private var sawEnd = false
    /// The app that has the call, once its End button was found.
    @ObservationIgnored private var callApp: pid_t?
    /// Where FaceTime's window was before it was put into the corner.
    @ObservationIgnored private var place: CGPoint?
    /// Its size before Underlay made it larger, and the size last asked for.
    @ObservationIgnored private var size: CGSize?
    @ObservationIgnored private var fitted: CGSize?

    /// The app may ask the user something before the call is placed, so it stays in view until then.
    func follow(_ title: String, _ kind: Call.Kind, stage: Stage) {
        stage.stepBack()
        guard #available(macOS 14.2, *) else { return }
        loop?.cancel()
        putBack()
        call = CallProgress(title: title, kind: kind, now: .now)
        wantsWindow = false
        isMuted = nil
        isEnding = false
        notice = nil
        fitted = nil
        back = CallReturn()
        looks = 0
        sawEnd = false
        callApp = nil
        mirror.forget()
        self.stage = stage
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
        // Looking through another app's window takes time, so every other look. Before the call is read, as End may be pressed meanwhile.
        var hasEnd: Bool?
        if looks % 2 == 0, AXIsProcessTrusted() {
            let controls = await Task.detached { CallControls.find() }.value
            hasEnd = controls.canHangUp
            if let app = controls.app { callApp = app }
            isMuted = controls.isMuted
        }
        looks += 1
        guard var call else { return false }
        let before = call
        call.hear(sound, now: .now)
        // The End button went away and the voices stopped, or the app quit: the call is over now rather than after three seconds of
        // silence, and also if it failed before any sound was heard. A look that found no button while the voices go on was too slow.
        if hasEnd == true { sawEnd = true } else if hasEnd == false, sawEnd, !sound.isTalking { call.end(now: .now) }
        if running.isEmpty, sawEnd || before.isPlaced { call.end(now: .now) }
        guard !call.isOver(now: .now) else {
            self.call = nil
            await mirror.stop()
            putBack()
            return false
        }
        if call != before { self.call = call }
        guard call.isPlaced else {
            // Left in the corner if Underlay ended in the middle of a call. The user has to see it now.
            if call.phase == .asking, AXIsProcessTrusted(), let corner = CallWindow.corner {
                await Task.detached { CallWindow.putBack(to: CGPoint(x: 200, y: 120), from: corner) }.value
            }
            isMuted = nil
            // Also when the call was ended by End here, between two looks: the window must not stay in the corner, out of reach.
            if mirror.size != nil { await mirror.stop() }
            putBack()
            return true
        }
        if !before.isPlaced || Date.now < hidesUntil(call) { await putAway() }
        rememberPlace()
        if mirrors, !wantsWindow, place != nil, stage?.isWatching() == true {
            if looks % 4 == 1 || mirror.size == nil {
                await fitWindow()
                await mirror.follow()
            }
            await mirror.lookForChrome()
        } else if mirror.size != nil {
            await mirror.stop()
        }
        return true
    }

    private var running: [NSRunningApplication] { Self.apps.flatMap(NSRunningApplication.runningApplications) }

    private var mirrors: Bool { showsVideo && call?.kind == .faceTimeVideo && CallMirror.isAllowed && AXIsProcessTrusted() }

    /// The app comes to the front again when someone answers. Later it is the user who brings it there.
    private func hidesUntil(_ call: CallProgress) -> Date {
        if case .connected(let start) = call.phase { start.addingTimeInterval(5) } else { .distantFuture }
    }

    private var isInFront: Bool { Self.apps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "") }

    /// Out of view, past the corner of the screen. Hiding is the second choice: macOS then puts some other app to the front, whoever was
    /// there, and the window's picture stops. Moving needs Accessibility.
    private func putAway() async {
        guard !wantsWindow else { return }
        let tookOver = isInFront
        if tookOver {
            back.putAway(now: .now)
            await goBack()
        }
        if AXIsProcessTrusted(), let corner = CallWindow.corner {
            // Hidden before Underlay was allowed to move it.
            for app in running where app.isHidden { app.unhide() }
            if let found = await Task.detached(operation: { CallWindow.putAway(to: corner) }).value {
                if place == nil || found != corner { place = found }
                return
            }
        }
        let shown = running.filter { $0.isActive || !$0.isHidden }
        guard !shown.isEmpty else { return }
        back.putAway(now: .now)
        shown.forEach { $0.hide() }
        // macOS takes a moment to choose the next app.
        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(120))
            if !isBack { await goBack() }
        }
    }

    private var isBack: Bool {
        let front = NSWorkspace.shared.frontmostApplication
        return switch back.place {
        case .underlay: front == .current
        case .app(let id): front?.processIdentifier == id
        }
    }

    /// FaceTime remembers where its window was, and its size, so it must not stay in the corner or this large.
    private func putBack() {
        guard let place, let corner = CallWindow.corner else { return }
        let size = size
        (self.place, self.size, fitted) = (nil, nil, nil)
        Task.detached { CallWindow.putBack(to: place, from: corner, size: size) }
    }

    /// As large as the picture's space in the tab, for a sharp picture. Asked again only when that space changes, as FaceTime may keep a
    /// size of its own.
    private func fitWindow() async {
        guard let space = videoSpace, space.width > 100, space.height > 100, space != fitted, let corner = CallWindow.corner else { return }
        fitted = space
        if let before = await Task.detached(operation: { CallWindow.fit(into: space, at: corner) }).value, size == nil { size = before }
    }

    /// When Underlay quits, there is no time for another thread.
    func shutDown() {
        loop?.cancel()
        if let place, let corner = CallWindow.corner { CallWindow.putBack(to: place, from: corner, size: size) }
        (place, size) = (nil, nil)
    }

    private func rememberPlace() {
        guard let front = NSWorkspace.shared.frontmostApplication, !Self.apps.contains(front.bundleIdentifier ?? "") else { return }
        back.see(front == .current ? .underlay : .app(front.processIdentifier), now: .now)
    }

    /// To where the user was when the app came to the front.
    private func goBack() async {
        var app = NSRunningApplication.current
        if case .app(let id) = back.place, let other = NSRunningApplication(processIdentifier: id) {
            app = other
            other.activate()
        } else {
            stage?.comeBack()
        }
        // macOS doesn't always let an app behind another one come to the front by itself. Accessibility may do it.
        let id = app.processIdentifier
        if AXIsProcessTrusted() {
            _ = await Task.detached { AXUIElementSetAttributeValue(AXUIElementCreateApplication(id), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }.value
        }
        for _ in 0..<10 where isInFront { try? await Task.sleep(for: .milliseconds(30)) }
    }

    /// For everything that isn't offered here: the window of the app that has the call, back where it was and in front of Underlay.
    /// Only that app: FaceTime and Phone both run during a call, and bringing both up left the wrong one in front.
    func showWindow() {
        wantsWindow = true
        stage?.stepBack()
        let place = self.place ?? CGPoint(x: 200, y: 120), size = size
        (self.place, self.size, fitted) = (nil, nil, nil)
        let app = callApp.flatMap(NSRunningApplication.init(processIdentifier:)) ?? running.first { $0.bundleIdentifier == Self.app(for: call?.kind) } ?? running.first
        Task {
            await mirror.stop()
            // In place before it comes to the front, or it comes to the front out of sight.
            if AXIsProcessTrusted(), let corner = CallWindow.corner { await Task.detached { CallWindow.putBack(to: place, from: corner, size: size) }.value }
            guard let app else { return }
            app.unhide()
            NSApp.yieldActivation(to: app)
            app.activate(options: .activateAllWindows)
            let id = app.processIdentifier
            if AXIsProcessTrusted() { await Task.detached { CallWindow.raise(id) }.value }
        }
    }

    /// FaceTime has video calls; Phone the others since macOS 26.
    private static func app(for kind: Call.Kind?) -> String {
        guard kind != .faceTimeVideo, #available(macOS 26, *) else { return "com.apple.FaceTime" }
        return "com.apple.mobilephone"
    }

    /// Asks macOS for what is missing. It opens its own question, and lists Underlay in System Settings.
    func turnOnVideo() {
        showsVideo = true
        wantsWindow = false
        // For Underlay's own picture of you, which covers FaceTime's and its buttons.
        SelfCamera.ask()
        if !CallMirror.isAllowed { CGRequestScreenCaptureAccess() }
        if !AXIsProcessTrusted() { AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        Task { await putAway() }
    }

    var canShowVideo: Bool { CallMirror.isAllowed && AXIsProcessTrusted() }

    /// Ends the call in FaceTime or Phone, and says it is over only once it is. Before, the call was over here at once whatever happened
    /// there, so when FaceTime's End button couldn't be found the tab went back to the list while the call went on, out of sight.
    func hangUp() {
        guard let call, !call.isEnded, !isEnding else { return }
        isEnding = true
        notice = nil
        let corner = CallWindow.corner, app = callApp, name = CallStage.app(call.kind)
        Task {
            defer { isEnding = false }
            switch await Task.detached(operation: { CallControls.hangUp(app: app, corner: corner) }).value {
            case .pressedEnd:
                // FaceTime ends a call at once when its End button is pressed.
                self.call?.end(now: .now)
                return
            case .closedWindow:
                // Closing the call's window ends it; heard to be sure.
                for _ in 0..<12 {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard self.call?.isEnded == false else { return }
                    let sound = await Task.detached { Self.listen() }.value
                    if !sound.isTalking, !sound.isRinging {
                        self.call?.end(now: .now)
                        return
                    }
                }
            case .nothing:
                break
            }
            guard self.call?.isEnded == false else { return }
            notice = "\(name) didn’t let Underlay end the call. End it there."
            showWindow()
        }
    }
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
    enum Ending { case pressedEnd, closedWindow, nothing }

    /// And the app whose End button it is.
    static func find() -> (isMuted: Bool?, canHangUp: Bool, app: pid_t?) {
        guard AXIsProcessTrusted() else { return (nil, false, nil) }
        let mute = element(.mute), end = element(.hangUp)
        return (mute.map { $0.isMuted }, end != nil, end?.app)
    }

    static func press(_ command: Command) {
        guard AXIsProcessTrusted(), let found = element(command) else { return }
        AXUIElementPerformAction(found.element, kAXPressAction as CFString)
    }

    /// FaceTime's End button is in its window only while its controls show, and they hide when the pointer isn't over the window, which
    /// it never is in the corner. Neither FaceTime nor Phone has End in its menus (looked on macOS 26.6, 2026-12-16). So without the
    /// button, the call's own window is closed, which ends the call; only the window Underlay put into the corner, or the app's only one.
    static func hangUp(app: pid_t?, corner: CGPoint?) -> Ending {
        guard AXIsProcessTrusted() else { return .nothing }
        if let end = element(.hangUp), AXUIElementPerformAction(end.element, kAXPressAction as CFString) == .success { return .pressedEnd }
        let apps = CallMonitor.apps.flatMap(NSRunningApplication.runningApplications).sorted { a, _ in a.processIdentifier == app }
        for app in apps {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            let windows = value(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
            let inCorner = windows.filter { window in
                guard let corner, let point = value(window, kAXPositionAttribute), CFGetTypeID(point) == AXValueGetTypeID() else { return false }
                var place = CGPoint.zero
                return AXValueGetValue(point as! AXValue, .cgPoint, &place) && abs(place.x - corner.x) < 60 && abs(place.y - corner.y) < 60
            }
            for window in inCorner.isEmpty ? (windows.count == 1 ? windows : []) : inCorner {
                guard let close = value(window, kAXCloseButtonAttribute), CFGetTypeID(close) == AXUIElementGetTypeID(),
                      AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) == .success else { continue }
                return .closedWindow
            }
        }
        return .nothing
    }

    private static func element(_ command: Command) -> (element: AXUIElement, isMuted: Bool, app: pid_t)? {
        for app in CallMonitor.apps.flatMap(NSRunningApplication.runningApplications) {
            let root = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            for window in value(root, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                if let button = first(in: window, where: { string($0, kAXIdentifierAttribute) == (command == .mute ? "toggleMicMenuButton" : "leaveButton") }) {
                    return (button, isOff(button), app.processIdentifier)
                }
            }
            // Mute is also in the Video menu; End is in no menu.
            guard command == .mute, let bar = value(root, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
            let names: Set = ["Mute", "Unmute"]
            if let item = first(in: bar as! AXUIElement, where: {
                string($0, kAXRoleAttribute) == kAXMenuItemRole && names.contains(string($0, kAXTitleAttribute)) && value($0, kAXEnabledAttribute) as? Bool == true
            }) {
                return (item, string(item, kAXTitleAttribute) == "Unmute" || !string(item, kAXMenuItemMarkCharAttribute).isEmpty, app.processIdentifier)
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
