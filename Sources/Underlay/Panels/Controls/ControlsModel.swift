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
    private var awake: IOPMAssertionID?
    private var trialTask: Task<Void, Never>?

    init(engine: any ControlsEngine, openPage: @escaping (SettingsPage) -> Void) {
        self.engine = engine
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
        case .allowedAlways: attempt { try engine.setBluetooth(!(bluetooth ?? false)) }
        default: openPage(.bluetoothPrivacy)
        }
    }

    func toggleDark() { attempt { try engine.setDark(!isDark) } }
    func toggleNightShift() { attempt { try engine.setNightShift(!(nightShift ?? false)) } }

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

    func setBrightness(_ value: Double) {
        brightness = value
        engine.setBrightness(value)
    }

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
