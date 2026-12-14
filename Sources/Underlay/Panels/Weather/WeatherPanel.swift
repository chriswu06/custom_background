import AppKit
import SwiftUI
import UnderlayCore

/// Today and the next days at one place.
final class WeatherPanel: PanelContent {
    static let isBuilt = true

    let view: NSView
    private let model: WeatherModel
    private let state = WeatherViewState()
    private var refreshing: Task<Void, Never>?

    init(context: PanelContext) {
        let locate: (@MainActor () async throws -> WeatherPlace)? = if context.isDemo { nil } else { { try await MacLocation.shared.findPlace() } }
        model = WeatherModel(client: WeatherClient(transport: context.isDemo ? DemoWeather() as any HTTPTransport : URLSession.underlay),
                             defaults: context.isDemo ? nil : .standard, locate: locate)
        let hosting = NSHostingView(rootView: WeatherView(model: model, state: state, overlay: context.overlay, showTranslucent: context.showTranslucent))
        hosting.sizingOptions = []
        view = hosting
        if context.isDemo { Task { [model] in await model.choose(DemoWeather.place) } }
    }

    /// Only while someone can see it. The model decides whether it is time for a new forecast.
    func didShow() {
        refreshing?.cancel()
        refreshing = Task { [model, state] in
            while !Task.isCancelled {
                await model.refresh()
                state.ticks += 1
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func didHide() {
        refreshing?.cancel()
        refreshing = nil
    }

    func shutDown() { didHide() }

    func focus() { state.focusRequests += 1 }
    var takesLetters: Bool { model.place == nil || state.isChoosing }
}

@MainActor @Observable
final class WeatherViewState {
    /// The user is looking for another city.
    var isChoosing = false
    var focusRequests = 0
    /// Goes up every minute, since the hours pass without a new forecast.
    var ticks = 0
}

/// Answers like Open-Meteo, with made-up weather.
struct DemoWeather: HTTPTransport {
    static let place = try! JSONDecoder().decode(WeatherPlace.self, from: Data(#"{"name":"Harbor Town","region":"Demo Coast","latitude":0,"longitude":0}"#.utf8))

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        if request.url?.host()?.hasPrefix("geocoding") == true {
            return (Data(#"{"results":[{"name":"Harbor Town","admin1":"Demo Coast","latitude":0,"longitude":0},{"name":"Harbor Hill","admin1":"Demo Inland","latitude":1,"longitude":1}]}"#.utf8), response)
        }
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now), hour = calendar.dateInterval(of: .hour, for: .now)!.start
        let hours = (0..<26).map { hour.addingTimeInterval(Double($0) * 3600) }, days = (0..<8).map { calendar.date(byAdding: .day, value: $0, to: today)! }
        func isDay(_ date: Date) -> Int { (7..<18).contains(calendar.component(.hour, from: date)) ? 1 : 0 }
        let codes = [2, 3, 61, 61, 80, 2, 0, 0], highs = [6.0, 5, 8, 9, 7, 4, 3, 5], lows = [-1.0, 1, 4, 5, 2, -2, -4, -1], rain = [10.0, 20, 85, 70, 45, 5, 0, 0]
        let answer: [String: Any] = [
            "timezone": TimeZone.current.identifier, "utc_offset_seconds": TimeZone.current.secondsFromGMT(),
            "current": ["temperature_2m": 3.4, "apparent_temperature": 0.8, "weather_code": 2, "is_day": isDay(.now), "wind_speed_10m": 14, "relative_humidity_2m": 71],
            "hourly": ["time": hours.map(\.timeIntervalSince1970), "temperature_2m": hours.indices.map { 3 + 3 * cos(Double($0) / 4) },
                       "precipitation_probability": hours.indices.map { $0 > 14 ? Double($0 - 14) * 7 : 0 }, "weather_code": hours.indices.map { $0 > 17 ? 61 : $0 > 8 ? 3 : 2 },
                       "is_day": hours.map(isDay)] as [String: Any],
            "daily": ["time": days.map(\.timeIntervalSince1970), "weather_code": codes, "temperature_2m_max": highs, "temperature_2m_min": lows,
                      "precipitation_probability_max": rain, "sunrise": days.map { $0.timeIntervalSince1970 + 7.2 * 3600 },
                      "sunset": days.map { $0.timeIntervalSince1970 + 16.6 * 3600 }] as [String: Any],
        ]
        return (try JSONSerialization.data(withJSONObject: answer), response)
    }
}
