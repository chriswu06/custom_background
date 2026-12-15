import Foundation
import Observation

/// The weather at one place.
@MainActor @Observable
public final class WeatherModel {
    private static let key = "weatherPlace", followsKey = "weatherFollowsMac"
    private static let freshness: TimeInterval = 30 * 60
    /// After a failure.
    private static let pause: TimeInterval = 2 * 60
    /// What was measured longer ago than this isn't the weather now.
    private static let expiry: TimeInterval = 3 * 3600

    public private(set) var place: WeatherPlace?
    public private(set) var forecast: Forecast?
    /// When the forecast was loaded.
    public private(set) var loaded: Date?
    public private(set) var problem: String?
    public private(set) var isLoading = false
    /// What the last search found; nil without one.
    public private(set) var found: [WeatherPlace]?
    public private(set) var isSearching = false
    public private(set) var searchProblem: String?

    /// Whether the place is where this Mac is.
    public private(set) var followsMac: Bool { didSet { defaults?.set(followsMac, forKey: Self.followsKey) } }
    /// Why it isn't known where this Mac is.
    public private(set) var locationProblem: String?
    public private(set) var isLocating = false

    /// Where this Mac is; nil if nothing can tell.
    @ObservationIgnored private let locate: (@MainActor () async throws -> WeatherPlace)?
    @ObservationIgnored private var located: Date?
    @ObservationIgnored private let client: WeatherClient
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var failed: Date?
    @ObservationIgnored private var searches = 0

    /// `defaults` is nil for the demo, which saves nothing.
    public init(client: WeatherClient, defaults: UserDefaults?, locate: (@MainActor () async throws -> WeatherPlace)? = nil, now: @escaping () -> Date = { .now }) {
        self.locate = locate
        followsMac = locate != nil && defaults?.object(forKey: Self.followsKey) as? Bool ?? true
        self.client = client
        self.defaults = defaults
        self.now = now
        place = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(WeatherPlace.self, from: $0) }
    }

    // MARK: What to show

    public var current: Forecast.Now? { loaded.map { now().timeIntervalSince($0) < Self.expiry } == true ? forecast?.now : nil }
    /// From the hour that is running.
    public var hours: [Forecast.Hour] { (forecast?.hours ?? []).filter { $0.id + 3600 > now() } }
    /// From today, at that place.
    public var days: [Forecast.Day] {
        guard let forecast else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = forecast.timeZone
        let today = calendar.startOfDay(for: now())
        return Array(forecast.days.filter { calendar.startOfDay(for: $0.id) >= today }.prefix(7))
    }

    // MARK: Loading

    /// Asks again if the forecast is old, or `always`.
    public func refresh(always: Bool = false) async {
        await findMac(always: always)
        guard let place, !isLoading else { return }
        if !always {
            if let failed, now().timeIntervalSince(failed) < Self.pause { return }
            if failed == nil, let loaded, now().timeIntervalSince(loaded) < Self.freshness { return }
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let answer = try await client.forecast(for: place)
            guard place == self.place else { return }
            (forecast, loaded, problem, failed) = (answer, now(), nil, nil)
        } catch {
            // Called off because nobody is looking any more: nothing went wrong, and the next look asks again at once.
            guard place == self.place, !Self.isCalledOff(error) else { return }
            problem = error is DecodingError ? "Open-Meteo’s answer couldn’t be read." : error.localizedDescription
            failed = now()
        }
    }

    public func dismissProblem() { problem = nil }

    /// A task or a request that was cancelled.
    static func isCalledOff(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        let error = error as NSError
        return error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
    }

    // MARK: The place

    public func search(_ name: String) async {
        searches += 1
        let search = searches
        searchProblem = nil
        guard !name.allSatisfy(\.isWhitespace) else {
            (found, isSearching) = (nil, false)
            return
        }
        isSearching = true
        do {
            let places = try await client.places(named: name, language: Locale.current.language.languageCode?.identifier ?? "en")
            guard search == searches else { return }
            found = places
        } catch {
            guard search == searches else { return }
            (found, searchProblem) = (nil, error.localizedDescription)
        }
        isSearching = false
    }

    public func choose(_ place: WeatherPlace) async {
        (followsMac, locationProblem) = (false, nil)
        take(place)
        await refresh()
    }

    /// Back to where this Mac is.
    public func followMac() async {
        guard locate != nil else { return }
        (followsMac, located) = (true, nil)
        await refresh()
    }

    private func findMac(always: Bool) async {
        guard followsMac, let locate, !isLocating else { return }
        if !always, let located, now().timeIntervalSince(located) < (locationProblem == nil ? Self.freshness : Self.pause) { return }
        isLocating = true
        defer { isLocating = false }
        located = now()
        do {
            let place = try await locate()
            // The user may have chosen a city meanwhile.
            guard followsMac else { return }
            locationProblem = nil
            // A few streets further the weather is the same.
            if let old = self.place, old.name == place.name, abs(old.latitude - place.latitude) < 0.05, abs(old.longitude - place.longitude) < 0.05 { return }
            take(place)
        } catch {
            if Self.isCalledOff(error) {
                located = nil
            } else if followsMac {
                locationProblem = error.localizedDescription
            }
        }
    }

    private func take(_ place: WeatherPlace) {
        self.place = place
        defaults?.set(try? JSONEncoder().encode(place), forKey: Self.key)
        (forecast, loaded, problem, failed, found) = (nil, nil, nil, nil, nil)
        isLoading = false
    }
}
