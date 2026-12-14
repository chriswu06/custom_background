import SwiftUI
import UnderlayCore

struct FocusView: View {
    let model: FocusModel
    let state: FocusViewState
    let overlay: OverlayState
    let openSettings: () -> Void

    private var timer: FocusTimer { model.timer }
    private var isWork: Bool { timer.phase == .work }
    private var color: Color { isWork ? .accentColor : .green }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: PanelID.focus.title, overlay: overlay) {
                Button(action: openSettings) { Image(systemName: "slider.horizontal.3") }
                    .help("Lengths of the rounds and breaks")
                    .accessibilityLabel("Focus timer settings")
            }
            GeometryReader { space in
                let side = min(max(min(space.size.height - 190, space.size.width * 0.6), 120), 380)
                VStack(spacing: 18) {
                    clock(side: side)
                    dots
                    // They keep their room, so that the ring stays where it is in the background.
                    buttons.opacity(overlay.isInteractive ? 1 : 0)
                    Text(note).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
                        .frame(height: 36, alignment: .top)
                }
                .padding(.horizontal, PanelMetrics.sidePadding)
                .frame(width: space.size.width, height: space.size.height)
            }
        }
    }

    // MARK: The ring

    @ViewBuilder private func clock(side: CGFloat) -> some View {
        if case .running(let until) = timer.run, state.isShown {
            // On the second, so that the numbers change evenly.
            TimelineView(.periodic(from: until.addingTimeInterval(-timer.left(at: .now, model.plan).rounded(.up)), by: 1)) { context in
                ring(left: timer.left(at: context.date, model.plan), side: side)
            }
        } else {
            ring(left: timer.left(at: .now, model.plan), side: side)
        }
    }

    private func ring(left: TimeInterval, side: CGFloat) -> some View {
        let width = side * 0.045, length = timer.length(model.plan)
        return ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: width)
            Circle().trim(from: 0, to: length > 0 ? min(left / length, 1) : 0)
                .stroke(color.gradient, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(timer.isRunning ? 1 : 0.5)
            VStack(spacing: side * 0.02) {
                Text(Self.time(left)).font(.system(size: side * 0.24, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(title).font(.system(size: max(side * 0.055, 12), weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .padding(width / 2)
        .frame(width: side, height: side)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Duration.seconds(left.rounded(.up)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)) + " left")
    }

    private static func time(_ left: TimeInterval) -> String {
        let seconds = Int(left.rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var title: String {
        if case .paused = timer.run { return "Paused" }
        return switch timer.phase {
        case .work: "Round \(timer.rounds + 1) of \(max(model.plan.cycle, timer.rounds + 1))"
        case .shortBreak: "Break"
        case .longBreak: "Long break"
        }
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(0..<max(model.plan.cycle, timer.rounds), id: \.self) { index in
                let isDone = index < timer.rounds
                Circle().fill(isDone ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.12)))
                    .overlay { if index == timer.rounds, isWork { Circle().strokeBorder(Color.accentColor, lineWidth: 1.5) } }
                    .frame(width: 9, height: 9)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(timer.rounds) of \(model.plan.cycle) rounds done")
    }

    // MARK: Controls

    private var buttons: some View {
        HStack(spacing: 10) {
            Button("End") { model.end() }
                .disabled(timer == FocusTimer())
                .help("Back to the first round")
            Button(action: model.toggle) {
                Label(main.title, systemImage: main.symbol).frame(minWidth: 84)
            }
            .buttonStyle(.borderedProminent)
            .tint(color)
            .help("\(main.title) (Space)")
            Button("Skip") { model.skip() }
                .help(isWork ? "Go to the break" : "Go to the next round")
        }
        .controlSize(.large)
    }

    private var main: (title: String, symbol: String) {
        switch timer.run {
        case .waiting: ("Start", "play.fill")
        case .running: ("Pause", "pause.fill")
        case .paused: ("Resume", "play.fill")
        }
    }

    private var note: String {
        let today = model.today
        let done = today.rounds == 0 ? "No rounds finished today yet"
            : "Today: \(today.rounds == 1 ? "1 round" : "\(today.rounds) rounds"), \(FocusModel.minutes(today.minutes))"
        return isWork && timer.isRunning ? done + "\nBadges and alerts are hidden until the break" : done
    }
}
