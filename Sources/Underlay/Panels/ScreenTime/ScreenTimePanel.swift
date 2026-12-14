import AppKit
import IOKit.pwr_mgt
import SwiftUI
import UnderlayCore

/// How long each app was in front today.
final class ScreenTimePanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    var takesLetters: Bool { false }

    init(context: PanelContext) {
        let hosting = NSHostingView(rootView: ScreenTimeView(model: SharedScreenTime.model(context), overlay: context.overlay))
        hosting.sizingOptions = []
        view = hosting
    }

    /// The numbers are as new as the tab.
    func didShow() { SharedScreenTime.look() }

    static func follow(isOn: Bool, context: PanelContext) {
        if isOn { _ = SharedScreenTime.model(context) } else { SharedScreenTime.end() }
    }
}

/// The one count. It goes on while the panel is turned on, whether or not it is on screen.
@MainActor
enum SharedScreenTime {
    private static var current: (model: ScreenTimeModel, watcher: FrontAppWatcher?)?

    static func model(_ context: PanelContext) -> ScreenTimeModel {
        if let current { return current.model }
        let file = URL.applicationSupportDirectory.appending(path: "Underlay/screen-time.json", directoryHint: .notDirectory)
        let calendar = { () -> Calendar in
            // Days are saved by this calendar, whichever one the Mac shows.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            return calendar
        }
        let model: ScreenTimeModel
        if context.isDemo {
            model = .demo(calendar: calendar)
            current = (model, nil)
        } else {
            model = ScreenTimeModel(file: file, calendar: calendar)
            current = (model, FrontAppWatcher(model: model))
        }
        return model
    }

    static func look() { current?.watcher?.look() }

    static func end() {
        current?.watcher?.end()
        current = nil
    }
}

/// Looks which app is in front, and whether someone is there.
@MainActor
private final class FrontAppWatcher {
    /// Without a key or the pointer moving for this long, nobody is there.
    private static let patience: TimeInterval = 120
    /// In front while the screen is locked or saved.
    private static let absent: Set = ["com.apple.loginwindow", "com.apple.ScreenSaver.Engine"]

    private let model: ScreenTimeModel
    private var tokens: [any NSObjectProtocol] = []
    private var timer: Timer?

    init(model: ScreenTimeModel) {
        self.model = model
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didWakeNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            })
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.sample(nil) }
            })
        }
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        // macOS may wake up for several timers at once.
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        look()
    }

    func look() {
        guard model.isOn else { return }
        model.sample(isSomeoneThere ? app : nil)
    }

    func end() {
        timer?.invalidate()
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        look()
        model.pause()
    }

    private var app: UsedApp? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let name = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        let id = app.bundleIdentifier ?? name
        return Self.absent.contains(id) ? nil : UsedApp(id: id, name: name)
    }

    private var isSomeoneThere: Bool {
        // `anyInputEventType` of the C header.
        guard let any = CGEventType(rawValue: ~0) else { return true }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) < Self.patience || isScreenKeptOn
    }

    /// As while a film plays.
    private var isScreenKeptOn: Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess, let status = status?.takeRetainedValue() as? [String: Int] else { return false }
        return (status[kIOPMAssertPreventUserIdleDisplaySleep] ?? 0) > 0
    }
}
