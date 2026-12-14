import Foundation
import Testing
@testable import UnderlayCore

@MainActor struct LeaveByTests {
    nonisolated private static let now = Date(timeIntervalSince1970: 1_781_000_040)
    nonisolated private static let home = TravelPlace(name: "Home", address: "1 Quay St, Harbor Town", latitude: 1, longitude: 2)
    nonisolated private static let cafe = TravelPlace(name: "Café Pier", address: "4 Main St, Harbor Town", latitude: 1.1, longitude: 2)

    private final class Service: TravelService, @unchecked Sendable {
        var found = [cafe]
        var minutes: Double? = 17.5
        var error: (any Error)?
        var searches: [String] = []
        var trips: [(mode: TravelMode, arrival: Date)] = []

        func places(_ text: String, near: TravelPlace?) async throws -> [TravelPlace] {
            searches.append(text)
            if let error { throw error }
            return found
        }
        func trip(from start: TravelPlace, to place: TravelPlace, by mode: TravelMode, arriving: Date) async throws -> Trip? {
            trips.append((mode, arriving))
            if let error { throw error }
            return minutes.map { Trip(departure: arriving.addingTimeInterval(-$0 * 60), duration: $0 * 60) }
        }
    }

    private final class Clock { var now = LeaveByTests.now }

    private func event(_ id: String = "a", hours: Double = 5, place: String? = "Cafe Pier, 4 Main Street, Harbor Town", answer: ResponseStatus? = nil) -> CalendarEvent {
        let start = Self.now.addingTimeInterval(hours * 3600)
        return CalendarEvent(id: id, location: place, start: EventDateTime(dateTime: start), end: EventDateTime(dateTime: start.addingTimeInterval(3600)),
                             attendees: answer.map { [Attendee(email: "me", responseStatus: $0, isSelf: true)] })
    }

    private func make(_ service: Service, _ clock: Clock = Clock(), defaults: UserDefaults? = nil) -> LeaveByModel {
        let model = LeaveByModel(service: service, defaults: defaults, now: { clock.now })
        if model.start == nil { model.start = Self.home }
        return model
    }

    @Test func tellsWhenToLeave() async throws {
        let service = Service(), model = make(service), event = event()
        await model.refresh([event])
        let note = try #require(model.note(for: event))
        // Down to the minute before, as the way is never shorter than measured.
        #expect(note.leave == Date(timeIntervalSince1970: (event.start.dateTime!.timeIntervalSince1970 / 60 - 17.5).rounded(.down) * 60))
        #expect(note.way == "18 min drive")
        #expect(note.place == Self.cafe)
        #expect(!note.isDue)
        #expect(service.trips.map(\.arrival) == [event.start.dateTime!])
        let route = try #require(model.route(to: event))
        #expect(route == googleMapsRoute(from: "Home, 1 Quay St, Harbor Town", to: "Café Pier, 4 Main St, Harbor Town", by: .driving))
    }

    @Test func asksNothingWithoutAStart() async {
        let service = Service(), model = make(service)
        model.start = nil
        await model.refresh([event()])
        #expect(service.searches.isEmpty && service.trips.isEmpty)
        #expect(model.note(for: event()) == nil)
    }

    @Test func onlyEventsToTravelTo() async {
        let service = Service(), model = make(service)
        var allDay = event("day"); allDay.start = EventDateTime(date: "2026-06-09"); allDay.end = allDay.start
        var cancelled = event("cancelled"); cancelled.status = "cancelled"
        await model.refresh([allDay, cancelled, event("late", hours: 25), event("past", hours: -0.1), event("none", place: nil), event("blank", place: " \n"),
                             event("no", answer: .declined), event("link", place: "https://example.com/room"), event("zoom", place: "Zoom Meeting"),
                             event("meet", place: "Google Meet"), event("teams", place: "Microsoft Teams Meeting"), event(CalendarStore.placeholderPrefix + "1")])
        #expect(service.searches.isEmpty)
        await model.refresh([event("yes", answer: .accepted), event("maybe", answer: .needsAction)])
        #expect(service.searches.count == 1, "The same place is looked up once.")
        #expect(service.trips.count == 2)
    }

    @Test func noNoteForAPlaceThatWasMistaken() async {
        let service = Service(), model = make(service)
        service.found = [TravelPlace(name: "Street 12", address: "Street 12, 13509 Harbor Town", latitude: 1, longitude: 2)]
        await model.refresh([event(place: "Room 4.12")])
        #expect(model.note(for: event(place: "Room 4.12")) == nil)
        #expect(service.trips.isEmpty)
        service.found.append(Self.cafe)
        await model.refresh([event()])
        #expect(model.note(for: event())?.place == Self.cafe, "The first one that fits.")
    }

    @Test func noNoteWithoutAWayOrForALongOne() async {
        for minutes in [nil, 0.5, 5 * 60] as [Double?] {
            let service = Service(), model = make(service)
            service.minutes = minutes
            await model.refresh([event()])
            #expect(model.note(for: event()) == nil)
            await model.refresh([event()])
            #expect(service.trips.count == 1, "Not asked again at once.")
        }
    }

    @Test func followsTheTraffic() async {
        let service = Service(), clock = Clock(), model = make(service, clock), event = event()
        await model.refresh([event])
        clock.now += 29 * 60
        await model.refresh([event])
        #expect(service.trips.count == 1)
        clock.now += 60
        service.minutes = 40
        await model.refresh([event])
        #expect(service.trips.count == 2)
        #expect(model.note(for: event)?.way == "40 min drive")
        // Less than two hours before leaving.
        clock.now = event.start.dateTime! - 100 * 60
        await model.refresh([event])
        clock.now += 5 * 60
        await model.refresh([event])
        #expect(service.trips.count == 4)
        #expect(service.searches.count == 1)
        clock.now = event.start.dateTime! - 40 * 60
        await model.refresh([event])
        #expect(model.note(for: event)?.isDue == true)
        clock.now = event.start.dateTime!
        await model.refresh([event])
        #expect(model.note(for: event) == nil)
    }

    @Test func keepsANoteThroughAFailureAndWaits() async {
        let service = Service(), clock = Clock(), model = make(service, clock), event = event()
        await model.refresh([event])
        service.error = URLError(.notConnectedToInternet)
        clock.now += 30 * 60
        await model.refresh([event, self.event("b")])
        #expect(model.note(for: event) != nil)
        #expect(model.problem != nil)
        let asked = service.trips.count
        clock.now += 60
        await model.refresh([event])
        #expect(service.trips.count == asked)
        clock.now += 60
        service.error = nil
        await model.refresh([event])
        #expect(service.trips.count == asked + 1)
        #expect(model.problem == nil)
    }

    @Test func movedEventAndOtherSettingsStartOver() async {
        let service = Service(), model = make(service)
        await model.refresh([event()])
        #expect(model.note(for: event(hours: 6)) == nil)
        #expect(model.note(for: event(place: "Elsewhere")) == nil)
        model.mode = .walking
        #expect(model.note(for: event()) == nil)
        await model.refresh([event()])
        #expect(model.note(for: event())?.way == "18 min walk")
        #expect(service.trips.last?.mode == .walking)
        model.start = nil
        #expect(model.note(for: event()) == nil)
        #expect(model.route(to: event()) == nil)
    }

    @Test func remembersItsSettings() throws {
        let name = "LeaveByTests-\(UUID())", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = LeaveByModel(service: Service(), defaults: defaults)
        #expect(model.start == nil && model.mode == .driving)
        model.start = Self.home
        model.mode = .transit
        let next = LeaveByModel(service: Service(), defaults: defaults)
        #expect(next.start == Self.home && next.mode == .transit)
        next.start = nil
        #expect(LeaveByModel(service: Service(), defaults: defaults).start == nil)
    }

    @Test func wordsForTheWay() {
        #expect(TravelMode.driving.way(of: 61) == "2 min drive")
        #expect(TravelMode.walking.way(of: 3600) == "1 h walk")
        #expect(TravelMode.transit.way(of: 65 * 60) == "1 h 5 min by transit")
    }

    @Test func fullNameOfAPlace() {
        #expect(Self.home.fullName == "Home, 1 Quay St, Harbor Town")
        #expect(TravelPlace(name: "4 Main St", address: "4 Main St, Harbor Town", latitude: 0, longitude: 0).fullName == "4 Main St, Harbor Town")
        #expect(TravelPlace(name: "Pier", address: "", latitude: 0, longitude: 0).fullName == "Pier")
    }
}
