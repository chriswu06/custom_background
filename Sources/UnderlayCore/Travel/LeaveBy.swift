import Foundation
import Observation

public enum TravelMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case driving, walking, transit

    public var id: Self { self }
    public var title: String { rawValue.capitalized }
    /// After a number of minutes.
    var noun: String {
        switch self {
        case .driving: "drive"
        case .walking: "walk"
        case .transit: "by transit"
        }
    }

    /// "18 min drive"
    func way(of duration: TimeInterval) -> String {
        let minutes = Int((duration / 60).rounded(.up)), (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
        let parts: [String?] = [hours > 0 ? "\(hours) h" : nil, rest > 0 || hours == 0 ? "\(rest) min" : nil, noun]
        return parts.compactMap { $0 }.joined(separator: " ")
    }
}

public struct TravelPlace: Codable, Equatable, Sendable {
    public let name: String
    public let address: String
    public let latitude: Double
    public let longitude: Double

    public init(name: String, address: String, latitude: Double, longitude: Double) {
        (self.name, self.address, self.latitude, self.longitude) = (name, address, latitude, longitude)
    }

    public var fullName: String {
        if address.isEmpty { return name }
        return name.isEmpty || address.hasPrefix(name) ? address : "\(name), \(address)"
    }
}

public struct Trip: Equatable, Sendable {
    public let departure: Date
    public let duration: TimeInterval

    public init(departure: Date, duration: TimeInterval) { (self.departure, self.duration) = (departure, duration) }
}

public protocol TravelService: Sendable {
    /// The best first; empty if there is none.
    func places(_ text: String, near: TravelPlace?) async throws -> [TravelPlace]
    /// Nil if there is no way.
    func trip(from start: TravelPlace, to place: TravelPlace, by mode: TravelMode, arriving: Date) async throws -> Trip?
}

/// When to leave for the coming events that have a place. Does nothing until the user says where from.
@MainActor @Observable
public final class LeaveByModel {
    public struct Note: Equatable, Sendable {
        public let place: TravelPlace
        public let leave: Date
        /// "18 min drive"
        public let way: String
        /// Whether it is time to go.
        public var isDue: Bool
    }

    private struct Settings: Codable {
        var start: TravelPlace?
        var mode = TravelMode.driving
    }
    /// A moved event, or one with another place, is a new one.
    private struct Key: Hashable {
        let id: String
        let start: Date
        let place: String
    }
    private struct Answer {
        let asked: Date
        var note: Note?
    }

    private static let key = "leaveBy"
    private static let freshness: TimeInterval = 30 * 60
    /// Near the time to leave, traffic matters.
    private static let soon: TimeInterval = 2 * 3600, soonFreshness: TimeInterval = 5 * 60
    /// After a failure.
    private static let pause: TimeInterval = 2 * 60
    /// Nobody needs a note for a shorter way, and a longer one is a journey to plan.
    private static let ways: ClosedRange<TimeInterval> = 60...4 * 3600
    private static let online = ["zoom", "teams", "webex", "meet", "online", "virtual", "phone", "facetime", "skype", "discord", "hangouts", "remote", "tbd"]

    private var settings: Settings { didSet { save() } }
    private var answers: [Key: Answer] = [:]
    /// Why the last question to Apple Maps wasn't answered.
    public private(set) var problem: String?

    /// Opens the page with the route.
    @ObservationIgnored public var openRoute: (URL) -> Void = { _ in }
    @ObservationIgnored public var openSettings: () -> Void = {}

    @ObservationIgnored private let service: any TravelService
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let hoursAhead: Double
    @ObservationIgnored private var places: [String: TravelPlace?] = [:]
    @ObservationIgnored private var failed: Date?

    /// `defaults` is nil for the demo, which saves nothing.
    public init(service: any TravelService, defaults: UserDefaults?, hoursAhead: Double = 24, now: @escaping () -> Date = Date.init) {
        self.service = service
        self.defaults = defaults
        self.hoursAhead = hoursAhead
        self.now = now
        settings = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    // MARK: Settings

    public var start: TravelPlace? {
        get { settings.start }
        set {
            settings.start = newValue
            places = [:]
            startOver()
        }
    }

    public var mode: TravelMode {
        get { settings.mode }
        set {
            settings.mode = newValue
            startOver()
        }
    }

    private func startOver() { (answers, problem, failed) = ([:], nil, nil) }

    private func save() { defaults?.set(try? JSONEncoder().encode(settings), forKey: Self.key) }

    public func search(_ text: String) async throws -> [TravelPlace] { try await service.places(text, near: nil) }

    // MARK: Notes

    public func note(for event: CalendarEvent) -> Note? { Self.key(of: event).flatMap { answers[$0]?.note } }

    public func route(to event: CalendarEvent) -> URL? {
        guard let start, let note = note(for: event) else { return nil }
        return travelRoute(from: start, to: note.place, by: mode)
    }

    /// Whether the event could get a note if it were near enough.
    public static func hasPlace(_ event: CalendarEvent) -> Bool { key(of: event) != nil }

    /// Asks for what is missing or old. To be called every minute.
    public func refresh(_ events: [CalendarEvent]) async {
        let coming = Set(events.compactMap(Self.key)).filter { $0.start > now() && $0.start <= now().addingTimeInterval(hoursAhead * 3600) }
        for key in answers.keys where !coming.contains(key) { answers[key] = nil }
        for (key, answer) in answers {
            if let note = answer.note, note.isDue != (note.leave <= now()) { answers[key]?.note?.isDue.toggle() }
        }
        guard let start else { return }
        if let failed, now().timeIntervalSince(failed) < Self.pause { return }
        let mode = mode
        for key in coming.sorted(by: { $0.start < $1.start }) where isOld(key) {
            do {
                let note = try await ask(key, start, mode)
                guard start == self.start, mode == self.mode, !Task.isCancelled else { return }
                answers[key] = Answer(asked: now(), note: note)
                (problem, failed) = (nil, nil)
            } catch {
                guard start == self.start, mode == self.mode, !Task.isCancelled else { return }
                (problem, failed) = ("Apple Maps hasn’t answered: \(error.localizedDescription)", now())
                return
            }
        }
    }

    private func isOld(_ key: Key) -> Bool {
        guard let answer = answers[key] else { return true }
        let isSoon = answer.note.map { $0.leave.timeIntervalSince(now()) < Self.soon } ?? false
        return now().timeIntervalSince(answer.asked) >= (isSoon ? Self.soonFreshness : Self.freshness)
    }

    private func ask(_ key: Key, _ start: TravelPlace, _ mode: TravelMode) async throws -> Note? {
        let place: TravelPlace?
        if let known = places[key.place] {
            place = known
        } else {
            place = try await service.places(key.place, near: start).first { Self.fits($0, key.place) }
            guard start == self.start else { return nil }
            places[key.place] = .some(place)
        }
        guard let place, let trip = try await service.trip(from: start, to: place, by: mode, arriving: key.start),
              Self.ways.contains(trip.duration) else { return nil }
        let leave = Date(timeIntervalSince1970: (trip.departure.timeIntervalSince1970 / 60).rounded(.down) * 60)
        return Note(place: place, leave: leave, way: mode.way(of: trip.duration), isDue: leave <= now())
    }

    // MARK: Places

    private static func key(of event: CalendarEvent) -> Key? {
        guard let start = event.start.dateTime, !event.isCancelled, event.myResponse != .declined,
              !event.id.hasPrefix(CalendarStore.placeholderPrefix), let location = event.location, !location.contains("://") else { return nil }
        let place = String(location.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200))
        let words = words(place)
        // "Phone Repair, 4 Main St" is a place.
        guard !words.isEmpty, place.contains(",") || words.isDisjoint(with: online) else { return nil }
        return Key(id: event.id, start: start, place: place)
    }

    /// Apple Maps finds something for almost everything: a street with a 12 in its name for "Room 4.12".
    private static func fits(_ place: TravelPlace, _ text: String) -> Bool {
        let wanted = words(text)
        return wanted.intersection(words(place.name + " " + place.address)).count * 2 > wanted.count
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}

/// The way to a place: by car on Waze's map, through its documented addresses. Waze knows no other ways, so those are Apple Maps'.
public func travelRoute(from start: TravelPlace, to place: TravelPlace, by mode: TravelMode) -> URL {
    let address: String, query: [(String, String)]
    if mode == .driving {
        address = "https://www.waze.com/live-map/directions"
        query = [("from", "ll.\(start.latitude),\(start.longitude)"), ("to", "ll.\(place.latitude),\(place.longitude)")]
    } else {
        address = "https://maps.apple.com/"
        query = [("saddr", start.fullName), ("daddr", place.fullName), ("dirflg", mode == .walking ? "w" : "r")]
    }
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    return URL(string: address + "?" + query.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&"))!
}
