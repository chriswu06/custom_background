import Foundation

/// The battery of an accessory connected over Bluetooth: AirPods and other headphones, a Magic Mouse, Keyboard or Trackpad.
/// An iPhone, iPad or Apple Watch isn't among them: macOS tells only its own Batteries widget about those.
public struct DeviceBattery: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case earbuds, headphones, mouse, keyboard, trackpad, other
    }

    /// One battery of the device: AirPods have three, named Left, Right and Case; most devices have one, without a name.
    public struct Part: Equatable, Sendable {
        public let name: String?
        public let percent: Int

        public init(_ name: String?, _ percent: Int) {
            self.name = name
            self.percent = percent
        }
    }

    public let id: String
    public let name: String
    public let kind: Kind
    public let parts: [Part]

    public init(id: String, name: String, kind: Kind, parts: [Part]) {
        (self.id, self.name, self.kind, self.parts) = (id, name, kind, parts)
    }

    /// The emptiest, which decides when to charge.
    public var lowest: Int { parts.map(\.percent).min() ?? 0 }

    public var symbolName: String {
        switch kind {
        case .earbuds: "airpods"
        case .headphones: "headphones"
        case .mouse: "magicmouse"
        case .keyboard: "keyboard"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .other: "battery.75percent"
        }
    }
}

public enum DeviceBatteries {
    /// What `system_profiler SPBluetoothDataType -json` says, with only the connected devices that report a battery.
    /// Anything it doesn't recognize is left out; a broken or huge answer gives none.
    public static func parse(_ data: Data) -> [DeviceBattery] {
        guard data.count < 4_000_000,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        return controllers.flatMap { controller -> [DeviceBattery] in
            let connected = controller["device_connected"] as? [[String: Any]] ?? []
            return connected.flatMap { entry in entry.compactMap { name, info in device(named: name, info as? [String: Any] ?? [:]) } }
        }
    }

    private static let partKeys: [(key: String, name: String?)] = [
        ("device_batteryLevelMain", nil), ("device_batteryLevel", nil),
        ("device_batteryLevelLeft", "Left"), ("device_batteryLevelRight", "Right"), ("device_batteryLevelCase", "Case"),
    ]

    private static func device(named name: String, _ info: [String: Any]) -> DeviceBattery? {
        var parts: [DeviceBattery.Part] = []
        for (key, partName) in partKeys {
            // 0 is what a part that isn't there or isn't known reads as.
            guard let text = info[key] as? String, let percent = Int(text.filter(\.isNumber)), (1...100).contains(percent) else { continue }
            if partName == nil, parts.contains(where: { $0.name == nil }) { continue }
            parts.append(.init(partName, percent))
        }
        guard !parts.isEmpty else { return nil }
        let minor = (info["device_minorType"] as? String ?? "").lowercased()
        let hasSides = parts.contains { $0.name == "Left" || $0.name == "Right" }
        let kind: DeviceBattery.Kind = switch minor {
        case _ where minor.contains("mouse"): .mouse
        case _ where minor.contains("keyboard"): .keyboard
        case _ where minor.contains("trackpad"): .trackpad
        case _ where minor.contains("head") || hasSides: hasSides ? .earbuds : .headphones
        default: .other
        }
        let id = info["device_address"] as? String ?? name
        return DeviceBattery(id: id, name: String(name.prefix(60)), kind: kind, parts: parts)
    }
}
