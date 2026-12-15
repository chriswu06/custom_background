import Foundation
import Testing
@testable import UnderlayCore

struct DeviceBatteriesTests {
    private func answer(_ connected: [[String: Any]], notConnected: [[String: Any]] = []) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["SPBluetoothDataType": [["controller_properties": ["controller_state": "attrib_on"],
                                                                               "device_connected": connected, "device_not_connected": notConnected]]])
    }

    @Test func airPodsHaveThreeBatteries() throws {
        let data = try answer([["Chris's AirPods Pro": ["device_address": "AA:BB", "device_minorType": "Headphones", "device_vendorID": "0x004C",
                                                         "device_batteryLevelLeft": "98%", "device_batteryLevelRight": "99%", "device_batteryLevelCase": "36%"]]])
        let devices = DeviceBatteries.parse(data)
        #expect(devices == [DeviceBattery(id: "AA:BB", name: "Chris's AirPods Pro", kind: .earbuds,
                                          parts: [.init("Left", 98), .init("Right", 99), .init("Case", 36)])])
        #expect(devices.first?.lowest == 36)
        #expect(devices.first?.symbolName == "airpods")
    }

    @Test func accessoriesHaveOne() throws {
        let data = try answer([["Mouse": ["device_minorType": "Mouse", "device_batteryLevelMain": "64%"]],
                               ["Keys": ["device_minorType": "Keyboard", "device_batteryLevelMain": "12%"]],
                               ["Pad": ["device_minorType": "Trackpad", "device_batteryLevelMain": "80%"]],
                               ["Max": ["device_minorType": "Headphones", "device_batteryLevelMain": "50%"]]])
        #expect(DeviceBatteries.parse(data).map(\.kind) == [.mouse, .keyboard, .trackpad, .headphones])
        #expect(DeviceBatteries.parse(data).map(\.parts) == [[.init(nil, 64)], [.init(nil, 12)], [.init(nil, 80)], [.init(nil, 50)]])
    }

    @Test func devicesWithoutABatteryOrNotConnectedAreLeftOut() throws {
        let data = try answer([["Speaker": ["device_minorType": "Loudspeaker"]],
                               ["Case unknown": ["device_minorType": "Headphones", "device_batteryLevelLeft": "40%", "device_batteryLevelCase": "0%"]]],
                              notConnected: [["Old": ["device_batteryLevelMain": "90%"]]])
        let devices = DeviceBatteries.parse(data)
        #expect(devices.map(\.name) == ["Case unknown"])
        #expect(devices.first?.parts == [.init("Left", 40)])
    }

    @Test func aBrokenAnswerGivesNone() {
        #expect(DeviceBatteries.parse(Data("not json".utf8)).isEmpty)
        #expect(DeviceBatteries.parse(Data(#"{"SPBluetoothDataType": "x"}"#.utf8)).isEmpty)
        #expect(DeviceBatteries.parse(Data(#"{"SPBluetoothDataType": [{"device_connected": [{"A": {"device_batteryLevelMain": "120%"}}]}]}"#.utf8)).isEmpty)
    }

    @Test func aRouteThatFailedIsTriedAgainAfterAMacOSUpdate() throws {
        let name = "ControlRoutes-\(UUID())", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let now = ControlRouteHealth(defaults: defaults, system: "Version 26.6.2 (Build 25G1)")
        #expect(now.works(.bluetooth))
        now.record(.bluetooth, worked: false)
        #expect(!now.works(.bluetooth))
        #expect(now.works(.nightShift))
        #expect(ControlRouteHealth(defaults: defaults, system: "Version 26.7 (Build 25H1)").works(.bluetooth))
        now.record(.bluetooth, worked: true)
        #expect(now.works(.bluetooth))
    }
}
