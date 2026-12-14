import Foundation

/// Finds every place, 18 minutes away.
public struct DemoTravel: TravelService {
    public static let home = TravelPlace(name: "Home", address: "1 Quay Street, Harbor Town", latitude: 52.5, longitude: 13.4)

    public init() {}

    public func places(_ text: String, near: TravelPlace?) async throws -> [TravelPlace] {
        [TravelPlace(name: "", address: text, latitude: 52.51, longitude: 13.41)]
    }

    public func trip(from start: TravelPlace, to place: TravelPlace, by mode: TravelMode, arriving: Date) async throws -> Trip? {
        Trip(departure: arriving.addingTimeInterval(-18 * 60), duration: 18 * 60)
    }
}
