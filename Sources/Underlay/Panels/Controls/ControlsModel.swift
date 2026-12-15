import AppKit
import CoreAudio
import CoreBluetooth
import IOKit.pwr_mgt
import UnderlayCore

/// What the Controls tab shows, read again every few seconds while it is open, and every change the user makes.
@MainActor @Observable
final class ControlsModel {
    private(set) var wifi: Bool?
    private(set) var bluetooth: Bool?
    private(set) var bluetoothAccess = CBManagerAuthorization.notDetermined
    private(set) var isDark = false
    private(set) var nightShift: Bool?
    private(set) var keepsAwake = false
    var brightness: Double?
    var volume: Double?
    private(set) var isMuted = false
    private(set) var outputs: [SoundDevice] = []
    private(set) var inputs: [SoundDevice] = []
    private(set) var output: AudioDeviceID?
    private(set) var input: AudioDeviceID?
    private(set) var screens: [ScreenInfo] = []
    private(set) var battery: BatteryReading?
    private(set) var storage: StorageReading?
    /// AirPods, a Magic Mouse and the like, read every half minute while the tab is open.
    private(set) var devices: [DeviceBattery] = []
    /// The routes that did nothing on this version of macOS: their switches open System Settings instead.
    private(set) var broken: Set<ControlRoute> = []
    private(set) var hasBuiltInDisplay = false
    private(set) var dock = DockOptions()
    private(set) var corners: [ScreenCorner: HotCornerAction] = [:]
    private(set) var finder = FinderOptions()
    private(set) var screenshots = ScreenshotOptions()
    private(set) var pointer = PointerOptions()
    /// What went wrong last, with the settings page that can fix it.
    private(set) var problem: (text: String, page: SettingsPage?)?
    /// Finder shows its options once it starts again.
    private(set) var finderNeedsRestart = false
    /// A new display size, and when it goes back unless kept.
    private(set) var trial: (screen: CGDirectDisplayID, before: ScreenMode, until: Date)?

    let engine: any ControlsEngine
    let openPage: (SettingsPage) -> Void
    private let routes: ControlRouteHealth
    private var awake: IOPMAssertionID?
    private var trialTask: Task<Void, Never>?
    private var checks: [ControlRoute: Task<Void, Never>] = [:]
    private var devicesRead = Date.distantPast
    private var devicesTask: Task<Void, Never>?

    init(engine: any ControlsEngine, routes: ControlRouteHealth, openPage: @escaping (SettingsPage) -> Void) {
        self.engine = engine
        self.routes = routes
        self.openPage = openPage
        (engine as? MacControlsEngine)?.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    func refresh() {
        wifi = engine.wifi()
        bluetoothAccess = engine.bluetoothAccess
        bluetooth = engine.bluetooth()
        isDark = engine.isDark()
        nightShift = engine.nightShift()
        brightness = engine.brightness()
        hasBuiltInDisplay = engine.hasBuiltInDisplay
        broken = Set(ControlRoute.allCases.filter { !routes.works($0) })
        if let sound = engine.volume() { volume = sound.level; isMuted = sound.isMuted } else { volume = nil }
        outputs = engine.devices(output: true)
        inputs = engine.devices(output: false)
        output = engine.currentDevice(output: true)
        input = engine.currentDevice(output: false)
        screens = engine.screens()
        battery = engine.battery()
        storage = engine.storage()
        dock = DockOptions(engine.domains)
        corners = HotCorners.read(engine.domains)
        finder = FinderOptions(engine.domains)
        screenshots = ScreenshotOptions(engine.domains)
        pointer = PointerOptions(engine.domains)
        if Date().timeIntervalSince(devicesRead) > 30 { readDevices() }
    }

    func readDevices() {
        devicesRead = Date()
        devicesTask?.cancel()
        devicesTask = Task { [weak self, engine] in
            let found = await engine.deviceBatteries()
            if !Task.isCancelled { self?.devices = found }
        }
    }

    // MARK: Routes that a macOS update may break

    /// Makes a change through a route Apple doesn't promise to keep, then reads it back after `wait`. One that didn't happen
    /// marks the route for this version of macOS, and its control then leads to System Settings.
    private func change(_ route: ControlRoute, wait: Duration, _ make: () throws -> Void, happened: @escaping @MainActor () -> Bool) {
        checks[route]?.cancel()
        do {
            try make()
        } catch ControlsError.notAllowed(let page) {
            problem = (ControlsError.notAllowed(page).localizedDescription, page)
            return refresh()
        } catch {
            return giveUp(route)
        }
        problem = nil
        refresh()
        checks[route] = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard let self, !Task.isCancelled else { return }
            if happened() { routes.record(route, worked: true) } else { giveUp(route) }
            refresh()
        }
    }

    private func giveUp(_ route: ControlRoute) {
        routes.record(route, worked: false)
        problem = switch route {
        case .bluetooth: ("This version of macOS didn't let Underlay switch Bluetooth. Its switch now opens System Settings.", .bluetooth)
        case .nightShift: ("This version of macOS didn't let Underlay switch Night Shift. Its switch now opens System Settings.", .displays)
        case .brightness: ("This version of macOS didn't let Underlay set the brightness directly, so it now steps it as the brightness keys do.", nil)
        }
        refresh()
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            problem = nil
        } catch ControlsError.notAllowed(let page) {
            problem = (ControlsError.notAllowed(page).localizedDescription, page)
        } catch {
            problem = (error.localizedDescription, nil)
        }
        refresh()
    }

    func dismissProblem() { problem = nil }

    // MARK: Switches

    func toggleWiFi() { attempt { try engine.setWiFi(!(wifi ?? false)) } }

    func toggleBluetooth() {
        switch bluetoothAccess {
        case .notDetermined: engine.askForBluetooth()
        case .allowedAlways:
            guard !broken.contains(.bluetooth), let isOn = bluetooth else { return openPage(.bluetooth) }
            // Bluetooth takes a moment to come on or go off.
            change(.bluetooth, wait: .seconds(3), { try engine.setBluetooth(!isOn) }) { [engine] in engine.bluetooth() == !isOn }
        default: openPage(.bluetoothPrivacy)
        }
    }

    func toggleDark() { attempt { try engine.setDark(!isDark) } }
    func toggleNightShift() {
        guard !broken.contains(.nightShift), let isOn = nightShift else { return openPage(.displays) }
        change(.nightShift, wait: .seconds(1), { try engine.setNightShift(!isOn) }) { [engine] in engine.nightShift() == !isOn }
    }

    /// Keeps the display on, as `caffeinate -d` does, until turned off or Underlay quits.
    func toggleAwake() {
        if let awake {
            IOPMAssertionRelease(awake)
            self.awake = nil
        } else {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     "Underlay: Keep awake, from the Controls tab" as CFString, &id)
            if result == kIOReturnSuccess { awake = id }
        }
        keepsAwake = awake != nil
    }

    func shutDown() {
        if let awake { IOPMAssertionRelease(awake) }
        awake = nil
    }

    // MARK: Sliders and menus

    /// The slider; read back once it rests. Only a change that left the display as it was counts as failed, as the Mac may
    /// adjust the brightness by itself.
    func setBrightness(_ value: Double) {
        let before = checks[.brightness] == nil ? brightness : nil
        brightness = value
        checks[.brightness]?.cancel()
        engine.setBrightness(value)
        checks[.brightness] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, !Task.isCancelled else { return }
            checks[.brightness] = nil
            guard let now = engine.brightness() else { return }
            if abs(now - value) < 0.05 { routes.record(.brightness, worked: true) }
            else if let before, abs(now - before) < 0.01, abs(value - before) > 0.05 { giveUp(.brightness) }
        }
    }

    func stepBrightness(up: Bool) { attempt { try engine.stepBrightness(up: up) } }

    func setVolume(_ value: Double) {
        volume = value
        engine.setVolume(value)
        if isMuted, value > 0 { setMuted(false) }
    }

    func setMuted(_ value: Bool) {
        engine.setMuted(value)
        isMuted = value
    }

    func setDevice(_ id: AudioDeviceID, output isOutput: Bool) {
        engine.setDevice(id, output: isOutput)
        refresh()
    }

    /// Changes the size at once, and back after fifteen seconds unless kept: a size the display can't show would leave nothing to click.
    func setMode(_ mode: ScreenMode, of screen: ScreenInfo) {
        let before = screen.current
        attempt { try engine.setMode(mode, of: screen.id) }
        guard problem == nil else { return }
        trial = (screen.id, before, Date().addingTimeInterval(15))
        trialTask?.cancel()
        trialTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.revertMode()
        }
    }

    func keepMode() {
        trialTask?.cancel()
        trial = nil
    }

    func revertMode() {
        trialTask?.cancel()
        guard let trial else { return }
        self.trial = nil
        attempt { try engine.setMode(trial.before, of: trial.screen) }
    }

    // MARK: Deeper settings

    func setDock(_ change: (inout DockOptions) -> Void) {
        var options = dock
        change(&options)
        dock = options
        attempt { try engine.setDock(options) }
    }

    func setCorner(_ corner: ScreenCorner, to action: HotCornerAction) {
        HotCorners.write(action, at: corner, to: engine.domains)
        corners[corner] = action
        Task {
            do { try await engine.restart(.dock) } catch { problem = (error.localizedDescription, nil) }
        }
    }

    func setFinder(_ change: (inout FinderOptions) -> Void) {
        var options = finder
        change(&options)
        options.write(to: engine.domains)
        finder = options
        finderNeedsRestart = true
    }

    func restartFinder() {
        Task {
            do {
                try await engine.restart(.finder)
                finderNeedsRestart = false
            } catch {
                problem = (error.localizedDescription, nil)
            }
        }
    }

    func setScreenshots(_ change: (inout ScreenshotOptions) -> Void) {
        var options = screenshots
        change(&options)
        options.write(to: engine.domains)
        screenshots = options
    }

    func setPointer(_ change: (inout PointerOptions) -> Void) {
        var options = pointer
        change(&options)
        options.write(to: engine.domains)
        pointer = options
    }
}
