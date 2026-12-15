import SwiftUI
import UnderlayCore

struct ClockView: View {
    let model: ClockModel
    @Bindable var state: ClockViewState
    let overlay: OverlayState
    @State private var query = ""
    @FocusState private var isTyping: Bool

    private var style: Date.FormatStyle { AppSettings().geometry.dateStyle }
    /// Seconds in Front; in Translucent the minute is enough, and costs less.
    private var ticksEverySecond: Bool { state.isShown && overlay.isInteractive }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: PanelID.clock.title, overlay: overlay) {
                Button { state.isAdding.toggle() } label: { Image(systemName: state.isAdding ? "xmark" : "plus") }
                    .help(state.isAdding ? "Stop adding a city" : "Add a city")
                    .accessibilityLabel(state.isAdding ? "Stop adding a city" : "Add a city")
            }
            TimelineView(schedule) { context in
                GeometryReader { space in
                    let size = min(space.size.width * 0.2, space.size.height * 0.3, 210)
                    VStack(spacing: 0) {
                        Spacer(minLength: 12)
                        face(context.date, size: max(size, 54))
                        Spacer(minLength: 12)
                        bottom(context.date)
                            .frame(maxWidth: 820)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 22)
                    }
                    .frame(width: space.size.width, height: space.size.height)
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: state.isAdding)
        .animation(.smooth(duration: 0.3), value: model.cities)
        .onChange(of: state.isAdding) { _, isAdding in
            isTyping = isAdding
            if !isAdding { query = "" }
        }
    }

    private var schedule: PeriodicTimelineSchedule {
        let step: TimeInterval = ticksEverySecond ? 1 : 60
        return .periodic(from: Date(timeIntervalSinceReferenceDate: (Date.now.timeIntervalSinceReferenceDate / step).rounded(.down) * step), by: step)
    }

    // MARK: Here

    private func face(_ date: Date, size: CGFloat) -> some View {
        let reading = ClockReading(date, style: style, zone: .current)
        return VStack(spacing: size * 0.08) {
            HStack(alignment: .firstTextBaseline, spacing: size * 0.08) {
                Text(reading.time)
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 0) {
                    if let period = reading.period {
                        Text(period).font(.system(size: size * 0.24, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                    }
                    if ticksEverySecond {
                        Text(reading.seconds).font(.system(size: size * 0.24, weight: .semibold, design: .rounded)).foregroundStyle(.tertiary)
                    }
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            Text(date.formatted(style.weekday(.wide).month(.wide).day()))
                .font(.system(size: max(size * 0.16, 15), weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Other places

    @ViewBuilder private func bottom(_ date: Date) -> some View {
        if state.isAdding && overlay.isInteractive {
            adding
        } else if !model.cities.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 14)], spacing: 14) {
                ForEach(model.cities, id: \.self) { city(TimeZone(identifier: $0) ?? .current, id: $0, at: date) }
            }
        } else if overlay.isInteractive {
            Button { state.isAdding = true } label: { Label("Add a City", systemImage: "plus") }
                .buttonStyle(.bordered).controlSize(.large)
        }
    }

    private func city(_ zone: TimeZone, id: String, at date: Date) -> some View {
        let reading = ClockReading(date, style: style, zone: zone)
        let isDay = WorldClock.isDaytime(zone, at: date)
        let note = [WorldClock.dayWord(zone, from: .current, at: date, calendar: style.calendar),
                    WorldClock.difference(zone, from: .current, at: date)].compactMap(\.self).joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(WorldClock.name(of: id)).font(.system(size: 15, weight: .semibold, design: .rounded)).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: isDay ? "sun.max.fill" : "moon.fill")
                    .foregroundStyle(isDay ? Color.orange : Color.indigo)
                    .accessibilityLabel(isDay ? "Day" : "Night")
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(reading.time).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                if let period = reading.period { Text(period).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(.secondary) }
            }
            Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(16)
        .accessibilityElement(children: .combine)
        .contextMenu { if overlay.isInteractive { Button("Remove \(WorldClock.name(of: id))", role: .destructive) { model.remove(id) } } }
    }

    private var adding: some View {
        let found = WorldClock.search(query).filter { !model.cities.contains($0) }
        return VStack(alignment: .leading, spacing: 6) {
            TextField("City, such as Paris or Tokyo", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .focused($isTyping)
                .onSubmit { if let first = found.first { add(first) } }
                .padding(.bottom, 4)
            ForEach(found, id: \.self) { id in
                Button { add(id) } label: {
                    HStack {
                        Text(WorldClock.name(of: id)).fontWeight(.semibold)
                        Text(id.split(separator: "/").dropLast().joined(separator: ", ").replacingOccurrences(of: "_", with: " "))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(ClockReading(.now, style: style, zone: TimeZone(identifier: id) ?? .current).time).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !query.isEmpty && found.isEmpty {
                Text("No place by that name. Try the largest city near it.").foregroundStyle(.secondary)
            } else if query.isEmpty {
                Text("Cities are named after their time zones, so pick the largest city near the place.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: 520)
        .glassCard(18)
        .onAppear { isTyping = true }
    }

    private func add(_ id: String) {
        model.add(id)
        state.isAdding = false
    }
}
