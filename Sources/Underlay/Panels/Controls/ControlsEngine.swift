import AppKit
import AudioToolbox
import CoreAudio
import CoreBluetooth
import CoreWLAN
import IOKit.ps
import IOKit.pwr_mgt
import UnderlayCore

struct SoundDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
}

struct ScreenInfo: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let name: String
    let isBuiltIn: Bool
    let current: ScreenMode
    let choices: [ScreenMode]
}

enum ControlsError: LocalizedError {
    case notAllowed(SettingsPage)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notAllowed(let page): "Underlay isn't allowed to do this yet. Allow it in System Settings → \(page.title)."
        case .failed(let text): text
        }
    }
}

/// What the Controls tab reads and changes. The Mac's, or a made-up one in the demo.
@MainActor
protocol ControlsEngine: AnyObject {
    var domains: PreferenceDomains { get }

    func wifi() -> Bool?
    func setWiFi(_ isOn: Bool) throws
    /// nil until Underlay may use Bluetooth.
    func bluetooth() -> Bool?
    var bluetoothAccess: CBManagerAuthorization { get }
    func askForBluetooth()
    func setBluetooth(_ isOn: Bool) throws
    func isDark() -> Bool
    func setDark(_ isOn: Bool) throws
    func nightShift() -> Bool?
    func setNightShift(_ isOn: Bool) throws
    /// The built-in display's, from 0 to 1; nil without one, or when macOS no longer tells.
    func brightness() -> Double?
    func setBrightness(_ value: Double)
    var hasBuiltInDisplay: Bool { get }
    /// As the brightness keys do: the way that lasts through macOS updates, but by steps, and only with Accessibility.
    func stepBrightness(up: Bool) throws
    /// Connected Bluetooth accessories that tell their battery.
    func deviceBatteries() async -> [DeviceBattery]
    func volume() -> (level: Double, isMuted: Bool)?
    func setVolume(_ level: Double)
    func setMuted(_ isMuted: Bool)
    func devices(output: Bool) -> [SoundDevice]
    func currentDevice(output: Bool) -> AudioDeviceID?
    func setDevice(_ id: AudioDeviceID, output: Bool)
    func screens() -> [ScreenInfo]
    func setMode(_ mode: ScreenMode, of screen: CGDirectDisplayID) throws
    func battery() -> BatteryReading?
    func storage() -> StorageReading?
    func setDock(_ options: DockOptions) throws
    /// Quits an app of macOS so that it reads its preferences again; it comes back by itself or is opened.
    func restart(_ app: RestartableApp) async throws
}

enum RestartableApp {
    case dock, finder

    var bundleID: String { self == .dock ? "com.apple.dock" : "com.apple.finder" }
}

// MARK: The Mac

@MainActor
final class MacControlsEngine: NSObject, ControlsEngine, CBCentralManagerDelegate {
    let domains: PreferenceDomains = MacPreferenceDomains()
    var onChange: () -> Void = {}
    private var bluetoothAsker: CBCentralManager?
    /// The modes macOS gave, to set one of them again.
    private var modes: [CGDirectDisplayID: [ScreenMode: CGDisplayMode]] = [:]

    // MARK: Wi-Fi: CoreWLAN, which macOS offers for this.

    func wifi() -> Bool? { CWWiFiClient.shared().interface().map { $0.powerOn() } }

    func setWiFi(_ isOn: Bool) throws {
        guard let interface = CWWiFiClient.shared().interface() else { throw ControlsError.failed("This Mac has no Wi-Fi.") }
        try interface.setPower(isOn)
    }

    // MARK: Bluetooth: macOS has no public way to switch it; IOBluetooth's own functions do, as Control Center does.

    private static let bluetoothLibrary = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY)

    var bluetoothAccess: CBManagerAuthorization { CBManager.authorization }

    func askForBluetooth() {
        // Making a manager is what asks.
        bluetoothAsker = CBCentralManager(delegate: self, queue: nil)
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in self.onChange() }
    }

    func bluetooth() -> Bool? {
        guard bluetoothAccess == .allowedAlways, let symbol = dlsym(Self.bluetoothLibrary, "IOBluetoothPreferenceGetControllerPowerState") else { return nil }
        typealias Get = @convention(c) () -> Int32
        return unsafeBitCast(symbol, to: Get.self)() != 0
    }

    func setBluetooth(_ isOn: Bool) throws {
        guard bluetoothAccess == .allowedAlways else { throw ControlsError.notAllowed(.bluetoothPrivacy) }
        guard let symbol = dlsym(Self.bluetoothLibrary, "IOBluetoothPreferenceSetControllerPowerState") else {
            throw ControlsError.failed("This macOS no longer lets apps switch Bluetooth. Use Control Center.")
        }
        typealias Set = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: Set.self)(isOn ? 1 : 0)
    }

    // MARK: Dark mode and the Dock: System Events, the scripting that macOS offers for them.

    func isDark() -> Bool { (domains.value("AppleInterfaceStyle", in: .global) as? String) == "Dark" }

    func setDark(_ isOn: Bool) throws {
        try run("tell application \"System Events\" to tell appearance preferences to set dark mode to \(isOn)")
    }

    func setDock(_ options: DockOptions) throws { try run(options.script) }

    private func run(_ source: String) throws {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return }
        // -1743: the user hasn't let Underlay control System Events.
        if (error[NSAppleScript.errorNumber] as? Int) == -1743 { throw ControlsError.notAllowed(.automation) }
        throw ControlsError.failed((error[NSAppleScript.errorMessage] as? String) ?? "System Events didn't do it.")
    }

    // MARK: Night Shift: CoreBrightness, which Control Center uses; no public way exists.

    private lazy var blueLight: NSObject? = {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        return (NSClassFromString("CBBlueLightClient") as? NSObject.Type)?.init()
    }()

    func nightShift() -> Bool? {
        let selector = NSSelectorFromString("getBlueLightStatus:")
        guard let client = blueLight, client.responds(to: selector) else { return nil }
        typealias Get = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool
        // A struct whose second byte says whether it is on; room to spare for what newer versions add.
        let status = UnsafeMutableRawPointer.allocate(byteCount: 128, alignment: 8)
        defer { status.deallocate() }
        status.initializeMemory(as: UInt8.self, repeating: 0, count: 128)
        guard unsafeBitCast(client.method(for: selector), to: Get.self)(client, selector, status) else { return nil }
        return status.load(fromByteOffset: 1, as: UInt8.self) != 0
    }

    func setNightShift(_ isOn: Bool) throws {
        let selector = NSSelectorFromString("setEnabled:")
        guard let client = blueLight, client.responds(to: selector) else { throw ControlsError.failed("This Mac has no Night Shift.") }
        typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Bool
        guard unsafeBitCast(client.method(for: selector), to: Set.self)(client, selector, isOn) else { throw ControlsError.failed("Night Shift didn't change.") }
    }

    // MARK: Brightness: DisplayServices, as the brightness keys use; built-in displays only.

    private static let displayLibrary = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private var builtIn: CGDirectDisplayID? { onlineDisplays().first { CGDisplayIsBuiltin($0) != 0 } }
    var hasBuiltInDisplay: Bool { builtIn != nil }

    func brightness() -> Double? {
        guard let display = builtIn, let symbol = dlsym(Self.displayLibrary, "DisplayServicesGetBrightness") else { return nil }
        typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        var value: Float = 0
        return unsafeBitCast(symbol, to: Get.self)(display, &value) == 0 ? Double(value) : nil
    }

    func setBrightness(_ value: Double) {
        guard let display = builtIn, let symbol = dlsym(Self.displayLibrary, "DisplayServicesSetBrightness") else { return }
        typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
        _ = unsafeBitCast(symbol, to: Set.self)(display, Float(min(max(value, 0), 1)))
    }

    func stepBrightness(up: Bool) throws {
        guard AXIsProcessTrusted() else { throw ControlsError.notAllowed(.accessibility) }
        // NX_KEYTYPE_BRIGHTNESS_UP and _DOWN from IOKit's ev_keymap.h, pressed and let go.
        let key = up ? 2 : 3
        for state in [0xA, 0xB] {
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | state << 8, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Accessories: system_profiler, Apple's own tool, whose answer the System Information app shows.

    func deviceBatteries() async -> [DeviceBattery] {
        guard let result = try? await runCommand(URL(fileURLWithPath: "/usr/sbin/system_profiler"), ["SPBluetoothDataType", "-json"], limit: .seconds(15)),
              result.status == 0 else { return [] }
        return DeviceBatteries.parse(result.output)
    }

    // MARK: Sound: Core Audio.

    private func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    func currentDevice(output: Bool) -> AudioDeviceID? {
        var place = address(output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &place, 0, nil, &size, &device) == noErr, device != 0 else { return nil }
        return device
    }

    func setDevice(_ id: AudioDeviceID, output: Bool) {
        var place = address(output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice)
        var device = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &place, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &device)
    }

    func devices(output: Bool) -> [SoundDevice] {
        var place = address(kAudioHardwarePropertyDevices), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &place, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &place, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput), count = UInt32(0)
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &count) == noErr, count > 0 else { return nil }
            var namePlace = address(kAudioObjectPropertyName), name: Unmanaged<CFString>?, nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &namePlace, 0, nil, &nameSize, &name) == noErr, let name else { return nil }
            return SoundDevice(id: id, name: name.takeRetainedValue() as String)
        }
    }

    func volume() -> (level: Double, isMuted: Bool)? {
        guard let device = currentDevice(output: true) else { return nil }
        var place = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        var level = Float32(0), size = UInt32(4)
        guard AudioObjectHasProperty(device, &place), AudioObjectGetPropertyData(device, &place, 0, nil, &size, &level) == noErr else { return nil }
        var mutePlace = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput), muted = UInt32(0)
        size = 4
        if AudioObjectHasProperty(device, &mutePlace) { AudioObjectGetPropertyData(device, &mutePlace, 0, nil, &size, &muted) }
        return (Double(level), muted != 0)
    }

    func setVolume(_ level: Double) {
        guard let device = currentDevice(output: true) else { return }
        var place = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        var value = Float32(min(max(level, 0), 1))
        AudioObjectSetPropertyData(device, &place, 0, nil, 4, &value)
    }

    func setMuted(_ isMuted: Bool) {
        guard let device = currentDevice(output: true) else { return }
        var place = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value = UInt32(isMuted ? 1 : 0)
        AudioObjectSetPropertyData(device, &place, 0, nil, 4, &value)
    }

    // MARK: Displays: Core Graphics.

    private func onlineDisplays() -> [CGDirectDisplayID] {
        var count = UInt32(0)
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return ids
    }

    private static func mode(_ mode: CGDisplayMode) -> ScreenMode {
        ScreenMode(width: mode.width, height: mode.height, pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                   refresh: mode.refreshRate, isUsable: mode.isUsableForDesktopGUI())
    }

    func screens() -> [ScreenInfo] {
        onlineDisplays().compactMap { id in
            guard let current = CGDisplayCopyDisplayMode(id),
                  let all = CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]
            else { return nil }
            var table: [ScreenMode: CGDisplayMode] = [:]
            for mode in all { table[Self.mode(mode)] = mode }
            modes[id] = table
            let name = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }?.localizedName
            let now = Self.mode(current)
            return ScreenInfo(id: id, name: name ?? "Display", isBuiltIn: CGDisplayIsBuiltin(id) != 0, current: now,
                              choices: ScreenModes.choices(Array(table.keys), current: now))
        }
    }

    func setMode(_ mode: ScreenMode, of screen: CGDirectDisplayID) throws {
        guard let chosen = modes[screen]?[mode] else { throw ControlsError.failed("That display no longer offers this size.") }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { throw ControlsError.failed("macOS didn't let the size change.") }
        CGConfigureDisplayWithDisplayMode(config, screen, chosen, nil)
        guard CGCompleteDisplayConfiguration(config, .permanently) == .success else { throw ControlsError.failed("macOS didn't let the size change.") }
    }

    // MARK: Battery and disk.

    func battery() -> BatteryReading? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int, let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = (description[isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int).flatMap { $0 >= 0 ? $0 : nil }
            return BatteryReading(percent: current * 100 / maximum, isCharging: isCharging,
                                  isOnPower: (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue, minutesLeft: minutes)
        }
        return nil
    }

    func storage() -> StorageReading? {
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = values.volumeAvailableCapacityForImportantUsage, let total = values.volumeTotalCapacity else { return nil }
        return StorageReading(free: free, total: Int64(total))
    }

    // MARK: Restarting the Dock or Finder.

    func restart(_ app: RestartableApp) async throws {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first else { return }
        switch app {
        case .dock:
            // It keeps nothing of the user's, and macOS starts it again at once.
            running.forceTerminate()
        case .finder:
            // Asked to quit, so that a copy it is making can say no.
            running.terminate()
            for _ in 0..<30 where !running.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
            guard running.isTerminated else { throw ControlsError.failed("Finder didn't quit, maybe because it is copying something. Try again when it is done.") }
            try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), configuration: .init())
        }
    }
}

// MARK: The demo

/// A made-up Mac: everything changes here and nowhere else.
@MainActor
final class DemoControlsEngine: ControlsEngine {
    let domains: PreferenceDomains = MemoryPreferenceDomains([.dock: ["tilesize": 52, "magnification": true, "wvous-br-corner": 14, "wvous-tl-corner": 2],
                                                              .finder: ["ShowPathbar": true]])
    private var state = (wifi: true, bluetooth: true, dark: false, nightShift: false, brightness: 0.7, volume: 0.45, muted: false)
    private var output: AudioDeviceID = 1, input: AudioDeviceID = 3
    private var mode = ScreenMode(width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, refresh: 120)

    func wifi() -> Bool? { state.wifi }
    func setWiFi(_ isOn: Bool) throws { state.wifi = isOn }
    func bluetooth() -> Bool? { state.bluetooth }
    var bluetoothAccess: CBManagerAuthorization { .allowedAlways }
    func askForBluetooth() {}
    func setBluetooth(_ isOn: Bool) throws { state.bluetooth = isOn }
    func isDark() -> Bool { state.dark }
    func setDark(_ isOn: Bool) throws { state.dark = isOn }
    func nightShift() -> Bool? { state.nightShift }
    func setNightShift(_ isOn: Bool) throws { state.nightShift = isOn }
    func brightness() -> Double? { state.brightness }
    func setBrightness(_ value: Double) { state.brightness = value }
    let hasBuiltInDisplay = true
    func stepBrightness(up: Bool) throws { state.brightness = min(max(state.brightness + (up ? 1 : -1) / 16, 0), 1) }
    func deviceBatteries() async -> [DeviceBattery] {
        [DeviceBattery(id: "1", name: "AirPods Pro", kind: .earbuds, parts: [.init("Left", 82), .init("Right", 80), .init("Case", 45)]),
         DeviceBattery(id: "2", name: "Magic Mouse", kind: .mouse, parts: [.init(nil, 18)]),
         DeviceBattery(id: "3", name: "Magic Keyboard", kind: .keyboard, parts: [.init(nil, 64)])]
    }
    func volume() -> (level: Double, isMuted: Bool)? { (state.volume, state.muted) }
    func setVolume(_ level: Double) { state.volume = level }
    func setMuted(_ isMuted: Bool) { state.muted = isMuted }
    func devices(output: Bool) -> [SoundDevice] {
        output ? [SoundDevice(id: 1, name: "MacBook Pro Speakers"), SoundDevice(id: 2, name: "Studio Headphones")]
            : [SoundDevice(id: 3, name: "MacBook Pro Microphone"), SoundDevice(id: 4, name: "Studio Headphones")]
    }
    func currentDevice(output: Bool) -> AudioDeviceID? { output ? self.output : input }
    func setDevice(_ id: AudioDeviceID, output: Bool) { if output { self.output = id } else { input = id } }
    func screens() -> [ScreenInfo] {
        let modes = [(1352, 878), (1512, 982), (1728, 1117), (1800, 1169)].map { ScreenMode(width: $0.0, height: $0.1, pixelWidth: $0.0 * 2, pixelHeight: $0.1 * 2, refresh: 120) }
        return [ScreenInfo(id: 1, name: "Built-in Retina Display", isBuiltIn: true, current: mode, choices: modes)]
    }
    func setMode(_ mode: ScreenMode, of screen: CGDirectDisplayID) throws { self.mode = mode }
    func battery() -> BatteryReading? { BatteryReading(percent: 76, isCharging: false, isOnPower: false, minutesLeft: 312) }
    func storage() -> StorageReading? { StorageReading(free: 212_000_000_000, total: 494_000_000_000) }
    func setDock(_ options: DockOptions) throws {
        for (key, value) in [("tilesize", options.size as Any), ("magnification", options.magnifies), ("autohide", options.hides),
                             ("orientation", options.edge.rawValue), ("mineffect", options.effect.rawValue)] {
            domains.set(value, key, in: .dock)
        }
    }
    func restart(_ app: RestartableApp) async throws {}
}
