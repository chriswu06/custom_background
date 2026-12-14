import Foundation

public struct WeatherPlace: Codable, Equatable, Sendable {
    public let name: String
    public let region: String?
    public let country: String?
    let latitude: Double
    let longitude: Double

    public init(name: String, region: String?, country: String?, latitude: Double, longitude: Double) {
        (self.name, self.region, self.country, self.latitude, self.longitude) = (name, region, country, latitude, longitude)
    }

    /// Tells places with the same name apart.
    public var details: String { [region, country].compactMap(\.self).filter { $0 != name }.joined(separator: ", ") }
}

/// The weather codes of the World Meteorological Organization, as far as Open-Meteo uses them.
public enum WeatherCondition: CaseIterable, Sendable {
    case clear, mostlyClear, partlyCloudy, cloudy, fog, drizzle, rain, heavyRain, freezingRain, showers, snow, heavySnow, thunderstorm

    init(code: Int) {
        self = switch code {
        case 0: .clear
        case 1: .mostlyClear
        case 2: .partlyCloudy
        case 45, 48: .fog
        case 51, 53, 55: .drizzle
        case 61, 63: .rain
        case 65, 82: .heavyRain
        case 56, 57, 66, 67: .freezingRain
        case 80, 81: .showers
        case 71, 73, 77, 85: .snow
        case 75, 86: .heavySnow
        case 95...99: .thunderstorm
        default: .cloudy
        }
    }

    public var title: String {
        switch self {
        case .clear: "Clear"
        case .mostlyClear: "Mostly clear"
        case .partlyCloudy: "Partly cloudy"
        case .cloudy: "Cloudy"
        case .fog: "Fog"
        case .drizzle: "Drizzle"
        case .rain: "Rain"
        case .heavyRain: "Heavy rain"
        case .freezingRain: "Freezing rain"
        case .showers: "Showers"
        case .snow: "Snow"
        case .heavySnow: "Heavy snow"
        case .thunderstorm: "Thunderstorm"
        }
    }

    /// An SF Symbol.
    public func symbolName(isDay: Bool) -> String {
        switch self {
        case .clear, .mostlyClear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .heavyRain: "cloud.heavyrain.fill"
        case .freezingRain: "cloud.sleet.fill"
        case .showers: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case .snow, .heavySnow: "cloud.snow.fill"
        case .thunderstorm: "cloud.bolt.rain.fill"
        }
    }
}

/// Temperatures are in °C, the wind in km/h, and chances and humidity in percent.
public struct Forecast: Equatable, Sendable {
    public struct Now: Equatable, Sendable {
        public let temperature, feelsLike, wind, humidity: Double
        public let condition: WeatherCondition
        public let isDay: Bool
    }

    public struct Hour: Equatable, Identifiable, Sendable {
        public let id: Date
        public let temperature: Double
        public let chanceOfRain: Double?
        public let condition: WeatherCondition
        public let isDay: Bool
    }

    public struct Day: Equatable, Identifiable, Sendable {
        /// When it begins at that place.
        public let id: Date
        public let low, high: Double
        public let chanceOfRain: Double?
        public let condition: WeatherCondition
        public let sunrise, sunset: Date?
    }

    public let now: Now
    public let hours: [Hour]
    public let days: [Day]
    public let timeZone: TimeZone
}

enum WeatherError: LocalizedError, Equatable {
    case busy
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .busy: "Open-Meteo has too many requests right now."
        case .http(let status): "Open-Meteo answered with an error (\(status))."
        }
    }
}

/// Asks Open-Meteo (https://open-meteo.com), which needs no account.
public struct WeatherClient: Sendable {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) { self.transport = transport }

    func places(named name: String, language: String) async throws -> [WeatherPlace] {
        struct Answer: Decodable {
            struct Place: Decodable {
                let name: String, admin1, country: String?
                let latitude, longitude: Double
            }
            let results: [Place]?
        }
        let answer: Answer = try await get("https://geocoding-api.open-meteo.com/v1/search", [
            ("name", name.trimmingCharacters(in: .whitespaces)), ("count", "8"), ("language", language), ("format", "json"),
        ])
        return (answer.results ?? []).map {
            WeatherPlace(name: $0.name, region: $0.admin1, country: $0.country, latitude: $0.latitude, longitude: $0.longitude)
        }
    }

    func forecast(for place: WeatherPlace) async throws -> Forecast {
        // About a kilometer, which is finer than the forecast.
        func short(_ degrees: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), degrees) }
        let answer: Answer = try await get("https://api.open-meteo.com/v1/forecast", [
            ("latitude", short(place.latitude)), ("longitude", short(place.longitude)), ("timezone", "auto"), ("timeformat", "unixtime"),
            ("forecast_days", "8"), ("forecast_hours", "26"),
            ("current", "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"),
            ("hourly", "temperature_2m,precipitation_probability,weather_code,is_day"),
            ("daily", "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
        ])
        return answer.forecast
    }

    private func get<Value: Decodable>(_ address: String, _ query: [(String, String)]) async throws -> Value {
        var parts = URLComponents(string: address)!
        parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let (data, response) = try await transport.send(URLRequest(url: parts.url!, timeoutInterval: 20))
        guard response.statusCode == 200 else { throw response.statusCode == 429 ? WeatherError.busy : .http(response.statusCode) }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private struct Answer: Decodable {
        struct Current: Decodable {
            let temperature_2m, apparent_temperature, wind_speed_10m, relative_humidity_2m: Double
            let weather_code, is_day: Int
        }
        struct Hourly: Decodable {
            let time: [Double]
            let temperature_2m, precipitation_probability: [Double?]
            let weather_code, is_day: [Int?]
        }
        struct Daily: Decodable {
            let time: [Double]
            let temperature_2m_max, temperature_2m_min, precipitation_probability_max, sunrise, sunset: [Double?]
            let weather_code: [Int?]
        }
        let timezone: String
        let utc_offset_seconds: Int
        let current: Current
        let hourly: Hourly
        let daily: Daily

        /// Hours and days without a temperature are left out.
        var forecast: Forecast {
            func at<Value>(_ list: [Value?], _ index: Int) -> Value? { list.indices.contains(index) ? list[index] : nil }
            func date(_ seconds: Double?) -> Date? { seconds.map(Date.init(timeIntervalSince1970:)) }
            return Forecast(
                now: .init(temperature: current.temperature_2m, feelsLike: current.apparent_temperature, wind: current.wind_speed_10m,
                           humidity: current.relative_humidity_2m, condition: WeatherCondition(code: current.weather_code), isDay: current.is_day == 1),
                hours: hourly.time.enumerated().compactMap { index, time in
                    guard let temperature = at(hourly.temperature_2m, index) else { return nil }
                    return .init(id: Date(timeIntervalSince1970: time), temperature: temperature, chanceOfRain: at(hourly.precipitation_probability, index),
                                 condition: WeatherCondition(code: at(hourly.weather_code, index) ?? -1), isDay: at(hourly.is_day, index) != 0)
                },
                days: daily.time.enumerated().compactMap { index, time in
                    guard let low = at(daily.temperature_2m_min, index), let high = at(daily.temperature_2m_max, index) else { return nil }
                    return .init(id: Date(timeIntervalSince1970: time), low: low, high: high, chanceOfRain: at(daily.precipitation_probability_max, index),
                                 condition: WeatherCondition(code: at(daily.weather_code, index) ?? -1),
                                 sunrise: date(at(daily.sunrise, index)), sunset: date(at(daily.sunset, index)))
                },
                timeZone: TimeZone(identifier: timezone) ?? TimeZone(secondsFromGMT: utc_offset_seconds) ?? .gmt)
        }
    }
}
