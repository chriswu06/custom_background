import MapKit
import UnderlayCore

/// Places and travel times from Apple Maps.
struct AppleMaps: TravelService {
    /// How far around the start a place is looked for first, in meters.
    private static let area: CLLocationDistance = 100_000

    func places(_ text: String, near: TravelPlace?) async throws -> [TravelPlace] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.address, .pointOfInterest]
        if let near { request.region = MKCoordinateRegion(center: near.coordinate, latitudinalMeters: Self.area, longitudinalMeters: Self.area) }
        do {
            return try await MKLocalSearch(request: request).start().mapItems.map {
                TravelPlace(name: $0.name ?? "", address: $0.placemark.title ?? "", latitude: $0.placemark.coordinate.latitude,
                            longitude: $0.placemark.coordinate.longitude)
            }
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        }
    }

    func trip(from start: TravelPlace, to place: TravelPlace, by mode: TravelMode, arriving: Date) async throws -> Trip? {
        let request = MKDirections.Request()
        request.source = start.mapItem
        request.destination = place.mapItem
        request.transportType = switch mode {
        case .driving: .automobile
        case .walking: .walking
        case .transit: .transit
        }
        request.arrivalDate = arriving
        do {
            let answer = try await MKDirections(request: request).calculateETA()
            // Trains and buses rarely arrive just in time.
            let departure = mode == .transit ? answer.expectedDepartureDate : arriving.addingTimeInterval(-answer.expectedTravelTime)
            return Trip(departure: departure, duration: answer.expectedTravelTime)
        } catch let error as MKError where error.code == .directionsNotFound || error.code == .placemarkNotFound {
            return nil
        }
    }
}

private extension TravelPlace {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var mapItem: MKMapItem { MKMapItem(placemark: MKPlacemark(coordinate: coordinate)) }
}
