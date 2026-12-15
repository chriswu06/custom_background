import SwiftUI
import UnderlayCore

struct FocusView: View {
    let model: FocusModel
    let state: FocusViewState
    let overlay: OverlayState
    let openSettings: () -> Void

    private var timer: FocusTimer { model.timer }
    private var isWork: Bool { timer.phase == .work }
    /// The tab's own tomato red for work, mint for the breaks.
    private var color: Color { isWork ? PanelID.focus.tint : .mint }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: PanelID.focus.title, overlay: overlay) {
                Button(action: openSettings) { Image(systemName: "slider.horizontal.3") }
                    .help("Lengths of the rounds and breaks")
                    .accessibilityLabel("Focus timer settings")
            }
            GeometryReader { space in
                let side = min(max(min(space.size.height - 250, space.size.width * 0.55), 130), 340)
                TimelineView(schedule) { context in
                    let left = timer.left(at: context.date, model.plan)
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ring(left: left, side: side)
                        rounds(left: left).padding(.top, side * 0.1)
                        // They keep their room, so that the ring stays where it is in the background.
                        buttons.padding(.top, side * 0.1).opacity(overlay.isInteractive ? 1 : 0)
                        Group { if timer == FocusTimer() { lengths } else { Text(note) } }
                            .font(.callout).foregroundStyle(.secondary).frame(height: 30).padding(.top, 14)
                            .opacity(overlay.isInteractive || timer != FocusTimer() ? 1 : 0)
                        Spacer(minLength: 0)
                        today.padding(.bottom, 18)
                    }
                    .frame(width: space.size.width, height: space.size.height)
                }
            }
        }
        .animation(.smooth(duration: 0.35), value: timer.phase)
    }

    /// On the second, so that the numbers change evenly, and only while there is something to see.
    private var schedule: PeriodicTimelineSchedule {
        guard case .running(let until) = timer.run, state.isShown else { return .periodic(from: .now, by: 3600) }
        return .periodic(from: until.addingTimeInterval(-timer.left(at: .now, model.plan).rounded(.up)), by: 1)
    }

    // MARK: The ring

    private func progress(_ left: TimeInterval) -> Double {
        let length = timer.length(model.plan)
        return length > 0 ? min(max(1 - left / length, 0), 1) : 0
    }

    private func ring(left: TimeInterval, side: CGFloat) -> some View {
        let width = side * 0.06, done = progress(left)
        return ZStack {
            Circle().fill(RadialGradient(colors: [color.opacity(timer.isRunning ? 0.22 : 0.08), .clear], center: .center, startRadius: side * 0.1, endRadius: side * 0.62))
                .padding(-side * 0.12)
            Circle().stroke(.primary.opacity(0.09), lineWidth: width)
            // What is left, so that the ring empties.
            Circle().trim(from: done, to: 1)
                .stroke(color.gradient, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(timer.isRunning || timer.run == .waiting ? 1 : 0.45)
            VStack(spacing: side * 0.015) {
                phaseLabel(size: max(side * 0.052, 12))
                Text(Self.time(left)).font(.system(size: side * 0.25, weight: .medium, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                Text(detail).font(.system(size: max(side * 0.05, 11))).foregroundStyle(.secondary)
            }
        }
        .padding(width / 2)
        .frame(width: side, height: side)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(phase.title), \(detail)")
        .accessibilityValue(Duration.seconds(left.rounded(.up)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)) + " left")
    }

    private static func time(_ left: TimeInterval) -> String {
        let seconds = Int(left.rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var phase: (title: String, symbol: String?) {
        switch timer.phase {
        case .work: ("Focus", nil)
        case .shortBreak: ("Break", "cup.and.saucer.fill")
        case .longBreak: ("Long break", "figure.walk")
        }
    }

    /// A work round has no picture: a dot, lit while the round runs, as on a recorder.
    private func phaseLabel(size: CGFloat) -> some View {
        HStack(spacing: size * 0.4) {
            if let symbol = phase.symbol {
                Image(systemName: symbol)
            } else {
                Circle().fill(timer.isRunning ? AnyShapeStyle(color) : AnyShapeStyle(.clear))
                    .overlay(Circle().strokeBorder(color, lineWidth: 1.5))
                    .frame(width: size * 0.55, height: size * 0.55)
            }
            Text(phase.title)
        }
        .font(.system(size: size, weight: .semibold))
        .foregroundStyle(color)
    }

    private var detail: String {
        switch timer.run {
        case .paused: "Paused"
        case .running(let until): "until \(until.formatted(AppSettings().geometry.dateStyle.hour().minute()))"
        case .waiting: isWork ? "Ready" : "Time for a break"
        }
    }

    // MARK: The rounds

    /// One bar for each round until the long break. The one that runs fills up.
    private func rounds(left: TimeInterval) -> some View {
        let count = max(model.plan.cycle, timer.rounds), current = min(timer.rounds + 1, count)
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { index in
                    let part = index < timer.rounds ? 1 : index == timer.rounds && isWork ? progress(left) : 0
                    Capsule().fill(.primary.opacity(0.12))
                        .overlay(alignment: .leading) { GeometryReader { Capsule().fill(PanelID.focus.tint).frame(width: $0.size.width * part) } }
                        .clipShape(.capsule)
                        .frame(width: 46, height: 6)
                }
            }
            Text(isWork ? "Round \(current) of \(count)" : timer.phase == .longBreak ? "All \(count) rounds done" : "\(timer.rounds) of \(count) rounds done")
                .font(.callout.weight(.medium)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Controls

    private var buttons: some View {
        HStack(spacing: 26) {
            side("stop.fill", "End", "Back to the first round", action: model.end).disabled(timer == FocusTimer())
            Button(action: model.toggle) {
                Image(systemName: main.symbol).font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 68, height: 68)
                    .background(color.gradient, in: .circle)
                    .shadow(color: color.opacity(0.35), radius: 10, y: 4)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("\(main.title) (Space)")
            .accessibilityLabel(main.title)
            side("forward.end.fill", "Skip", isWork ? "Go to the break" : "Go to the next round", action: model.skip)
        }
    }

    private func side(_ symbol: String, _ title: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 44, height: 44).background(.primary.opacity(0.08), in: .circle)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
        // The round buttons are on one line.
        .padding(.top, 18)
    }

    private var main: (title: String, symbol: String) {
        switch timer.run {
        case .waiting: ("Start", "play.fill")
        case .running: ("Pause", "pause.fill")
        case .paused: ("Resume", "play.fill")
        }
    }

    /// How long a round is, before the first one starts.
    private var lengths: some View {
        HStack(spacing: 6) {
            ForEach([15, 25, 45, 60], id: \.self) { minutes in
                let isOn = model.plan.work == minutes
                Button { model.plan.work = minutes } label: {
                    Text("\(minutes) min").monospacedDigit().fontWeight(isOn ? .semibold : .regular).foregroundStyle(isOn ? .primary : .secondary)
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(.primary.opacity(isOn ? 0.14 : 0.05), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private var note: String { isWork && timer.isRunning ? "Badges and alerts are hidden until the break" : "" }

    private var today: some View {
        let today = model.today
        return HStack(spacing: 12) {
            Text("Today").foregroundStyle(.secondary)
            if today.rounds == 0 {
                Text("No rounds yet")
            } else {
                // Counted as on paper: four strokes and one across.
                TallyMarks(count: today.rounds).foregroundStyle(color).accessibilityHidden(true)
                Text(today.rounds == 1 ? "1 round" : "\(today.rounds) rounds")
            }
            Rectangle().fill(.primary.opacity(0.18)).frame(width: 1, height: 14)
            Text("\(today.minutes) min focused").monospacedDigit()
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.primary.opacity(0.05), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}

/// Tally marks in groups of five, up to four groups; more are counted in the text beside them.
private struct TallyMarks: View {
    let count: Int

    var body: some View {
        let shown = min(count, 20), groups = (shown + 4) / 5
        HStack(spacing: 7) {
            ForEach(0..<groups, id: \.self) { group in
                Group5(strokes: min(shown - group * 5, 5))
            }
        }
        .frame(height: 13)
    }

    private struct Group5: View {
        let strokes: Int

        var body: some View {
            Canvas { context, size in
                var path = Path()
                let gap: CGFloat = 3.5
                for index in 0..<min(strokes, 4) {
                    let x = 1 + CGFloat(index) * gap
                    // A hand's strokes are not quite straight.
                    path.move(to: CGPoint(x: x + (index.isMultiple(of: 2) ? 0.3 : -0.2), y: 0.5))
                    path.addLine(to: CGPoint(x: x, y: size.height - 0.5))
                }
                if strokes == 5 {
                    path.move(to: CGPoint(x: -1, y: size.height - 2))
                    path.addLine(to: CGPoint(x: 1 + 3 * gap + 2, y: 2))
                }
                context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            .frame(width: 1 + 3 * gap + 2, height: 13)
        }

        private let gap: CGFloat = 3.5
    }
}
