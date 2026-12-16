import SwiftUI
import UnderlayCore

struct WeatherView: View {
    let model: WeatherModel
    @Bindable var state: WeatherViewState
    let overlay: OverlayState
    let showTranslucent: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: model.place?.name ?? PanelID.weather.title, overlay: overlay) {
                if model.place != nil {
                    Button { Task { await model.refresh(always: true) } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(model.isLoading)
                        .help(model.loaded.map { "Ask again. Last: \(time($0, in: .current))" } ?? "Ask again")
                        .accessibilityLabel("Reload")
                    Button { state.isChoosing.toggle() } label: { Image(systemName: model.followsMac ? "location.fill" : "mappin.and.ellipse") }
                        .help(model.followsMac ? "This is where your Mac is. Choose another city" : "Choose another city, or your Mac’s place")
                        .accessibilityLabel("Choose another city")
                }
            }
            if let problem = model.problem, overlay.isInteractive, model.forecast != nil {
                PanelNoticeRow(text: "\(problem) This is the forecast of \(model.loaded.map { time($0, in: .current) } ?? "before").", dismiss: model.dismissProblem)
            }
            if model.place == nil, model.isLocating {
                ProgressView("Looking where you are…").controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.place == nil || (state.isChoosing && overlay.isInteractive) {
                CitySearch(model: model, state: state, isInteractive: overlay.isInteractive)
            } else if model.forecast != nil {
                forecast
                credit
            } else if let problem = model.problem {
                ContentUnavailableView {
                    Label("No Forecast Yet", systemImage: "cloud.sun")
                } description: {
                    Text("Open-Meteo didn’t answer: \(problem)")
                } actions: {
                    if overlay.isInteractive { Button("Try Again") { Task { await model.refresh(always: true) } } }
                }
                .frame(maxWidth: 420, maxHeight: 260)
                .glassCard(22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: The forecast

    private var forecast: some View {
        GeometryReader { space in
            // Reading this redraws when an hour has passed.
            let _ = state.ticks
            ScrollView {
                // Wide, the days are a column of their own beside the weather now and the hours.
                Group {
                    if space.size.width > 980 {
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 14) {
                                today
                                card { hours }
                            }
                            card { days }.frame(width: 400)
                        }
                    } else {
                        VStack(spacing: 12) {
                            today
                            card { hours }
                            card { days }
                        }
                    }
                }
                .padding(.horizontal, PanelMetrics.contentInset)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .inColumn(PanelMetrics.boardWidth + PanelMetrics.contentInset * 2)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var today: some View {
        HStack(spacing: 22) {
            if let now = model.current {
                symbol(now.condition, isDay: now.isDay).font(.system(size: 58)).frame(width: 84)
                Text(degrees(now.temperature)).font(.numeral(64, weight: .thin)).displayTracking(64).fixedSize()
                VStack(alignment: .leading, spacing: 3) {
                    Text(now.condition.title).font(.sectionTitle)
                    if let day = model.days.first { Text("↑ \(degrees(day.high))  ↓ \(degrees(day.low))").monospacedDigit() }
                    Text("Feels like \(degrees(now.feelsLike)) · Wind \(wind(now.wind)) · Humidity \(Int(now.humidity.rounded())) %")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: "clock.badge.exclamationmark").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("The weather now isn’t known. The rest is from an older forecast.").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background { GlassBody(radius: 22, tint: tint) }
        .overlay(alignment: .top) {
            if let season = overlay.season {
                SeasonLedge(season: season).frame(height: SeasonLedge.height).padding(.horizontal, 14).offset(y: 1 - SeasonLedge.height)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        guard let now = model.current else { return .gray }
        return switch now.condition {
        case .clear, .mostlyClear: now.isDay ? .orange : .indigo
        case .partlyCloudy: now.isDay ? .blue : .indigo
        case .thunderstorm: .purple
        case .snow, .heavySnow, .freezingRain: .cyan
        default: .blue
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content().glassCard(16)
    }

    private var hours: some View {
        let hours = Array(model.hours.prefix(24)), hasRain = hours.contains { rain($0.chanceOfRain) != nil }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(hours.enumerated()), id: \.element.id) { index, hour in
                    let temperature = degrees(index == 0 ? model.current?.temperature ?? hour.temperature : hour.temperature)
                    VStack(spacing: 6) {
                        Text(index == 0 ? "Now" : hourText(hour.id)).font(.meta).foregroundStyle(.secondary)
                        symbol(hour.condition, isDay: hour.isDay).font(.title3).frame(height: 24)
                        Text(temperature).monospacedDigit()
                        // Kept free where there is none, so that everything is in line.
                        if hasRain { Text(rain(hour.chanceOfRain) ?? " ").font(.meta).foregroundStyle(.blue).monospacedDigit() }
                    }
                    .frame(width: 52)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(index == 0 ? "Now" : hourText(hour.id)), \(temperature), \(hour.condition.title)\(rain(hour.chanceOfRain).map { ", \($0) chance of rain" } ?? "")")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
        }
    }

    private var days: some View {
        let days = model.days, low = days.map(\.low).min() ?? 0, high = days.map(\.high).max() ?? 1
        return VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                if index > 0 { Divider().opacity(0.4) }
                HStack(spacing: 12) {
                    Text(name(day.id)).frame(width: 64, alignment: .leading)
                    symbol(day.condition, isDay: true).font(.title3).frame(width: 30)
                    Text(rain(day.chanceOfRain) ?? "").font(.meta).foregroundStyle(.blue).monospacedDigit().frame(width: 40, alignment: .leading)
                    Text(degrees(day.low)).foregroundStyle(.secondary).monospacedDigit().frame(width: 40, alignment: .trailing)
                    TemperatureBar(low: day.low, high: day.high, range: low...max(high, low + 1))
                    Text(degrees(day.high)).monospacedDigit().frame(width: 40, alignment: .trailing)
                }
                .padding(.vertical, 7)
                .help(sun(day))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name(day.id)), \(day.condition.title), \(degrees(day.low)) to \(degrees(day.high))\(rain(day.chanceOfRain).map { ", \($0) chance of rain" } ?? "")")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
    }

    /// Open-Meteo asks for it wherever its data is shown.
    private var credit: some View {
        Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
            .font(.meta).foregroundStyle(.secondary).padding(.bottom, 8)
            .padding(.leading, PanelMetrics.contentInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                // In Front the panel would cover the browser.
                showTranslucent()
                NSWorkspace.shared.open(url)
                return .handled
            })
    }

    // MARK: Words

    private func symbol(_ condition: WeatherCondition, isDay: Bool) -> some View {
        Image(systemName: condition.symbolName(isDay: isDay)).symbolRenderingMode(.multicolor)
            // White clouds would be lost on a light panel.
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
    }

    private func degrees(_ celsius: Double) -> String {
        let whole = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
        return Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: whole))
            .replacingOccurrences(of: "-0°", with: "0°")
    }

    private func wind(_ speed: Double) -> String {
        let isMetric = Locale.current.measurementSystem == .metric
        let value = Measurement(value: speed, unit: UnitSpeed.kilometersPerHour).converted(to: isMetric ? .kilometersPerHour : .milesPerHour)
        return value.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    private func rain(_ chance: Double?) -> String? { chance.flatMap { $0 >= 5 ? "\(Int($0.rounded())) %" : nil } }

    private func style(_ zone: TimeZone) -> Date.FormatStyle {
        var style = AppSettings().geometry.dateStyle
        style.timeZone = zone
        return style
    }

    private var zone: TimeZone { model.forecast?.timeZone ?? .current }
    private func time(_ date: Date, in zone: TimeZone) -> String { date.formatted(style(zone).hour().minute()) }
    private func hourText(_ date: Date) -> String { date.formatted(style(zone).hour()) }

    private func name(_ day: Date) -> String {
        day == model.days.first?.id && day <= .now ? "Today" : day.formatted(style(zone).weekday(.abbreviated))
    }

    private func sun(_ day: Forecast.Day) -> String {
        guard let sunrise = day.sunrise, let sunset = day.sunset else { return day.condition.title }
        return "\(day.condition.title). Sunrise \(time(sunrise, in: zone)), sunset \(time(sunset, in: zone))"
    }
}

/// Where a day's temperatures are within those of the week.
private struct TemperatureBar: View {
    let low, high: Double
    let range: ClosedRange<Double>

    var body: some View {
        GeometryReader { space in
            let length = range.upperBound - range.lowerBound, width = space.size.width
            let start = (low - range.lowerBound) / length * width, end = (high - range.lowerBound) / length * width
            Capsule().fill(.primary.opacity(0.1))
            Capsule().fill(LinearGradient(colors: [.cyan, .yellow, .orange], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(end - start, 5)).offset(x: min(start, width - 5))
        }
        .frame(height: 5)
    }
}

private struct CitySearch: View {
    let model: WeatherModel
    let state: WeatherViewState
    let isInteractive: Bool
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 44)).shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
            Text("Where?").font(.title2.weight(.semibold))
            if isInteractive {
                HStack(spacing: 8) {
                    TextField("City", text: $name).textFieldStyle(.roundedBorder).focused($isFocused).onSubmit(search)
                    Button("Search", action: search).disabled(name.allSatisfy(\.isWhitespace) || model.isSearching)
                    if state.isChoosing { Button("Cancel") { state.isChoosing = false } }
                }
                .frame(maxWidth: 380)
                if !model.followsMac || model.locationProblem != nil {
                    Button("Use My Location", systemImage: "location") {
                        state.isChoosing = false
                        Task { await model.followMac() }
                    }
                }
                if let problem = model.locationProblem {
                    Text(problem).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
                }
                result
                Text("The weather comes from Open-Meteo.com. It gets the name you type here, and the place of the weather, to about a kilometer. With My Location, Apple looks up the name of the place.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: state.focusRequests) { isFocused = true }
        .onAppear { if state.isChoosing { isFocused = true } }
    }

    private func search() { Task { await model.search(name) } }

    @ViewBuilder private var result: some View {
        if model.isSearching {
            ProgressView().controlSize(.small)
        } else if let problem = model.searchProblem {
            Text(problem).foregroundStyle(.red)
        } else if let found = model.found {
            if found.isEmpty { Text("There is no city with this name. Try it without the state or country.").foregroundStyle(.secondary) }
            VStack(spacing: 2) {
                ForEach(Array(found.enumerated()), id: \.offset) { _, place in
                    Button {
                        state.isChoosing = false
                        Task { await model.choose(place) }
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(place.name).fontWeight(.medium)
                            Text(place.details).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassCard(8, isRaised: false)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 380)
        }
    }
}
