import Foundation
import Testing
@testable import UnderlayCore

private let berlin = WeatherPlace(name: "Berlin", region: "State of Berlin", country: "Germany", latitude: 52.52437, longitude: 13.41053)

/// Three hours and two days, as Open-Meteo answered on 2026-12-13, with one chance of rain missing.
private let answer = """
{"latitude":52.51,"longitude":13.41,"utc_offset_seconds":3600,"timezone":"Europe/Berlin",
"current":{"time":1797222600,"interval":900,"temperature_2m":-0.6,"apparent_temperature":-4.1,"weather_code":77,"is_day":0,"wind_speed_10m":7.3,"relative_humidity_2m":89},
"hourly":{"time":[1797220800,1797224400,1797228000],"temperature_2m":[-0.6,-0.6,-0.4],"precipitation_probability":[100,null,30],"weather_code":[77,61,3],"is_day":[0,0,1]},
"daily":{"time":[1797202800,1797289200],"weather_code":[77,61],"temperature_2m_max":[1.8,9.5],"temperature_2m_min":[-0.6,1.8],
"precipitation_probability_max":[100,null],"sunrise":[1797232175,1797318628],"sunset":[1797259900,1797346300]}}
"""

@Suite struct WeatherClientTests {
    @Test func citiesAreLookedUpByName() async throws {
        let transport = FakeTransport()
        transport.enqueue(#"{"results":[{"id":1,"name":"Berlin","latitude":52.52437,"longitude":13.41053,"country":"Germany","admin1":"State of Berlin"},{"id":2,"name":"Nowhere","latitude":1,"longitude":2}]}"#)
        let found = try await WeatherClient(transport: transport).places(named: " São & Paulo ", language: "en")
        #expect(found.first == berlin)
        #expect(found.last?.details == "")
        #expect(berlin.details == "State of Berlin, Germany")
        let address = try #require(transport.requests.first?.url?.absoluteString)
        #expect(address.hasPrefix("https://geocoding-api.open-meteo.com/v1/search?name=S%C3%A3o%20%26%20Paulo&"))
    }

    @Test func noCityIsAnEmptyList() async throws {
        let transport = FakeTransport()
        transport.enqueue(#"{"generationtime_ms":0.1}"#)
        #expect(try await WeatherClient(transport: transport).places(named: "zzqq", language: "en").isEmpty)
    }

    @Test func aForecastIsRead() async throws {
        let transport = FakeTransport()
        transport.enqueue(answer)
        let forecast = try await WeatherClient(transport: transport).forecast(for: berlin)
        #expect(forecast.timeZone.identifier == "Europe/Berlin")
        #expect(forecast.now.temperature == -0.6 && forecast.now.feelsLike == -4.1 && forecast.now.condition == .snow && !forecast.now.isDay)
        #expect(forecast.hours.map(\.chanceOfRain) == [100, nil, 30])
        #expect(forecast.days.map(\.high) == [1.8, 9.5] && forecast.days[1].condition == .rain)
        // Only two decimals of the place are sent.
        let address = try #require(transport.requests.first?.url?.absoluteString)
        #expect(address.contains("latitude=52.52&longitude=13.41&"))
    }

    @Test func aRefusalIsAnError() async {
        let transport = FakeTransport()
        transport.enqueue(status: 429, #"{"error":true,"reason":"Too many"}"#)
        await #expect(throws: WeatherError.busy) { try await WeatherClient(transport: transport).forecast(for: berlin) }
        transport.enqueue(status: 500, "")
        await #expect(throws: WeatherError.http(500)) { try await WeatherClient(transport: transport).forecast(for: berlin) }
    }

    @Test func everyCodeHasAPictureAndWords() {
        for (code, condition) in [(0, WeatherCondition.clear), (1, .mostlyClear), (2, .partlyCloudy), (3, .cloudy), (45, .fog), (48, .fog), (51, .drizzle),
                                  (56, .freezingRain), (61, .rain), (65, .heavyRain), (66, .freezingRain), (71, .snow), (75, .heavySnow), (77, .snow),
                                  (80, .showers), (82, .heavyRain), (85, .snow), (86, .heavySnow), (95, .thunderstorm), (99, .thunderstorm), (12345, .cloudy)] {
            #expect(WeatherCondition(code: code) == condition)
        }
        for condition in WeatherCondition.allCases {
            #expect(!condition.title.isEmpty && !condition.symbolName(isDay: true).isEmpty)
        }
        #expect(WeatherCondition.clear.symbolName(isDay: false) == "moon.stars.fill")
    }
}

@MainActor @Suite struct WeatherModelTests {
    private final class Clock { var now = Date(timeIntervalSince1970: 1_797_222_900) }
    private let clock = Clock(), transport = FakeTransport(), suite = freshSuite()

    private func make() -> WeatherModel {
        WeatherModel(client: WeatherClient(transport: transport), defaults: suite, now: { [clock] in clock.now })
    }

    @Test func nothingIsAskedWithoutAPlace() async {
        let model = make()
        await model.refresh()
        #expect(model.place == nil && transport.requests.isEmpty)
    }

    @Test func aChosenPlaceIsSavedAndLoaded() async {
        transport.enqueue(answer)
        let model = make()
        await model.choose(berlin)
        #expect(model.forecast?.now.temperature == -0.6)
        #expect(make().place == berlin)
    }

    @Test func itIsAskedAgainOnlyAfterHalfAnHour() async {
        transport.enqueue(answer)
        let model = make()
        await model.choose(berlin)
        clock.now += 29 * 60
        await model.refresh()
        #expect(transport.requests.count == 1)
        clock.now += 60
        transport.enqueue(answer)
        await model.refresh()
        #expect(transport.requests.count == 2)
    }

    @Test func afterAFailureTheLastForecastStaysAndTheNextTryWaits() async {
        transport.enqueue(answer)
        let model = make()
        await model.choose(berlin)
        clock.now += 31 * 60
        transport.enqueue(status: 500, "")
        await model.refresh()
        #expect(model.forecast != nil && model.problem != nil)
        await model.refresh()
        #expect(transport.requests.count == 2)
        clock.now += 2 * 60
        transport.enqueue(answer)
        await model.refresh()
        #expect(model.problem == nil && transport.requests.count == 3)
    }

    @Test func whatIsOverIsLeftOut() async {
        transport.enqueue(answer)
        let model = make()
        await model.choose(berlin)
        #expect(model.hours.count == 3 && model.days.count == 2)
        clock.now = Date(timeIntervalSince1970: 1_797_224_400)
        #expect(model.hours.count == 2)
        clock.now = Date(timeIntervalSince1970: 1_797_289_200)
        #expect(model.days.count == 1)
    }

    @Test func anOldForecastIsNotShown() async {
        transport.enqueue(answer)
        let model = make()
        await model.choose(berlin)
        clock.now += 4 * 3600
        #expect(model.current == nil)
    }

    @Test func aSearchListsPlacesAndSaysWhenThereAreNone() async {
        let model = make()
        transport.enqueue(#"{"results":[{"id":1,"name":"Berlin","latitude":52.52437,"longitude":13.41053,"country":"Germany","admin1":"State of Berlin"}]}"#)
        await model.search("Berlin")
        #expect(model.found == [berlin])
        transport.enqueue("{}")
        await model.search("zzqq")
        #expect(model.found == [])
        await model.search("  ")
        #expect(model.found == nil && transport.requests.count == 2)
    }
}
