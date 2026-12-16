import SwiftUI
import UnderlayCore

struct MoldView: View {
    let game: MoldGame
    let state: MoldViewState
    let overlay: OverlayState

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Mold", overlay: overlay) {
                if game.phase != .home { Button("Home", systemImage: "house") { game.goHome() }.help("Back to Mold’s start page") }
            }
            if let problem = game.problem { ErrorBannerView(message: problem, dismiss: game.dismissProblem) }
            if game.phase == .home {
                MoldHome(game: game, isInteractive: overlay.isInteractive)
            } else {
                MoldStage(game: game, state: state, isInteractive: overlay.isInteractive)
            }
        }
    }
}

// MARK: The start page

/// Six tiles: the Daily and Endless play here and now; 1v1, Multiplayer, Friends and the leaderboards need an account, which comes later.
private struct MoldHome: View {
    let game: MoldGame
    let isInteractive: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack(alignment: .center, spacing: 22) {
                    MoldClayPicture().frame(width: 150, height: 150)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sculpt the shape").font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("Push, pinch and stretch the clay on Clay’s turntable until it matches the see-through shape. The closer the match, the higher the score.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    MoldStar()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    MoldTile(title: "Daily", symbol: "calendar", detail: dailyDetail, footnote: streakText, isOn: isInteractive && game.todaysDaily.next != nil && game.canSave) {
                        game.startDaily()
                    }
                    MoldTile(title: "1v1", symbol: "person.2", detail: "Best of five against a friend", footnote: nil, isOn: false) {}
                    MoldTile(title: "Multiplayer", symbol: "person.3", detail: "Up to eight, ranked each round", footnote: nil, isOn: false) {}
                    MoldTile(title: "Endless", symbol: "infinity", detail: "No timer: practice any shape", footnote: nil, isOn: isInteractive) {
                        game.startEndless()
                    }
                    MoldTile(title: "Friends", symbol: "person.crop.circle.badge.plus", detail: "By username or code", footnote: nil, isOn: false) {}
                    MoldTile(title: "Leaderboard", symbol: "list.number", detail: "Today’s Daily, worldwide and among friends", footnote: nil, isOn: false) {}
                }
                practice
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: PanelMetrics.columnWidth)
            .frame(maxWidth: .infinity)
        }
    }

    private var dailyDetail: String {
        let daily = game.todaysDaily
        if daily.isDone { return "\(daily.points) of \(daily.possible) today. New shapes at midnight." }
        if daily.results.isEmpty { return "Five shapes, easy to hard, a minute each" }
        return "Shape \(daily.results.count + 1) of \(daily.shapes.count) next · \(daily.points) so far"
    }

    private var streakText: String? {
        let streak = game.streak
        return streak > 0 ? "\(streak)-day streak" : nil
    }

    /// Endless with a shape chosen, and the best score of each.
    private var practice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Practice a shape").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                ForEach(MoldLibrary.shapes, id: \.self) { shape in
                    Button { game.startEndless(shape) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(shape.title).font(.system(.body, design: .rounded).weight(.semibold))
                            Text(game.records.best(shape).map { "Best \($0)%" } ?? shape.difficulty.title).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(!isInteractive)
                }
            }
        }
    }
}

private struct MoldTile: View {
    let title: String
    let symbol: String
    let detail: String
    let footnote: String?
    let isOn: Bool
    let action: () -> Void
    /// The tiles that need an account; there are none yet.
    private var isOnline: Bool { ["1v1", "Multiplayer", "Friends", "Leaderboard"].contains(title) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
                    Spacer()
                    if isOnline { Image(systemName: "lock.fill").foregroundStyle(.secondary) }
                }
                Text(title).font(.system(size: 19, weight: .bold, design: .rounded))
                Text(isOnline ? "Sign in to play online" : detail).font(.callout).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                Text(footnote ?? " ").font(.caption.weight(.semibold)).foregroundStyle(PanelID.mold.tint)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(isOnline ? 0.3 : 0.7), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .opacity(isOnline ? 0.55 : 1)
        .disabled(!isOn)
        .help(isOnline ? "\(title) comes with Mold accounts." : "")
    }
}

/// Clay in the season's outfit when the app has his picture; a lump of clay with a face until then.
private struct MoldClayPicture: View {
    var body: some View {
        if let still = ClayArt.still(ClayArt.season(.date)) {
            Image(decorative: still, scale: 1).resizable().interpolation(.high).scaledToFit()
        } else {
            ZStack {
                Ellipse().fill(Color(red: 0.86, green: 0.47, blue: 0.36)).frame(width: 110, height: 96).offset(y: 14)
                HStack(spacing: 18) {
                    Circle().frame(width: 9, height: 9)
                    Circle().frame(width: 9, height: 9)
                }
                .foregroundStyle(.black.opacity(0.75))
                .offset(y: 8)
            }
            .accessibilityLabel("Clay")
        }
    }
}

/// Clay's achievement: over 90% on the Clay shape fills it. That shape comes with the modeled ones, so for now it is an outline.
private struct MoldStar: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "star").font(.system(size: 34, weight: .semibold)).foregroundStyle(.yellow)
            Text("Clay’s star").font(.caption).foregroundStyle(.secondary)
        }
        .help("Score over 90% on the Clay shape to fill the star and win his special outfit. The Clay shape comes in a later update.")
    }
}

// MARK: Sculpting

private struct MoldStage: View {
    let game: MoldGame
    let state: MoldViewState
    let isInteractive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            MoldScene(game: game, state: state, isSculpting: isInteractive && game.phase == .playing, reduceMotion: reduceMotion)
            VStack(spacing: 0) {
                top
                Spacer()
                if game.phase == .playing { tools }
            }
            .padding(14)
            if case .finished(let result) = game.phase {
                MoldFinish(game: game, state: state, result: result, reduceMotion: reduceMotion)
            }
        }
    }

    private var top: some View {
        HStack(alignment: .top) {
            if let round = game.round {
                VStack(alignment: .leading, spacing: 2) {
                    Text(round.shape.title).font(.system(size: 24, weight: .bold, design: .rounded))
                    Text(subtitle(round)).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
            Spacer()
            if game.phase == .playing, game.round?.limit != nil {
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                    let left = game.timeLeft ?? 0
                    Text("\(Int(left.rounded(.up)))")
                        .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(left <= 10 ? Color.red : Color.primary)
                        .frame(minWidth: 64)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("\(Int(left.rounded(.up))) seconds left")
                }
            }
        }
    }

    private func subtitle(_ round: MoldRound) -> String {
        if let daily = game.currentDaily {
            let number = daily.results.lastIndex(where: { $0.shape == round.shape }).map { $0 + 1 } ?? daily.results.count
            return "Daily · shape \(number) of \(daily.shapes.count) · \(round.shape.difficulty.title)"
        }
        return "Endless · \(round.shape.difficulty.title)"
    }

    private var tools: some View {
        HStack(spacing: 14) {
            Picker("Tool", selection: Binding(get: { state.tool }, set: { state.tool = $0 })) {
                ForEach(Array(MoldStroke.Tool.allCases.enumerated()), id: \.element) { index, tool in
                    Text("\(tool.title)  \(index + 1)").tag(tool)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 280)
            Toggle("Target", isOn: Binding(get: { state.showsTarget }, set: { state.showsTarget = $0 }))
                .toggleStyle(.button)
                .help("Show or hide the see-through shape (T)")
            Text("Drag the clay · ⌥ pinch · ⇧ stretch · drag beside it or ← → to spin")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(-1)
            Spacer(minLength: 0)
            Button("Done") { game.finish() }
                .controlSize(.large)
                .help("Score the clay as it is (Return)")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        // Clay stands in the bottom right corner.
        .padding(.trailing, 96)
        .disabled(!isInteractive)
    }
}

private struct MoldScene: NSViewRepresentable {
    let game: MoldGame
    let state: MoldViewState
    let isSculpting: Bool
    let reduceMotion: Bool

    func makeNSView(context: Context) -> MoldSceneView {
        let view = MoldSceneView(frame: .zero)
        view.sculpt = { [game] stroke in game.apply(stroke) }
        return view
    }

    func updateNSView(_ view: MoldSceneView, context: Context) {
        view.tool = state.tool
        view.isSculpting = isSculpting
        view.reduceMotion = reduceMotion
        view.show(game.round, changes: game.clayChanges, showsTarget: state.showsTarget || game.phase != .playing)
        view.spin(to: state.spins)
    }
}

// MARK: FINISH

/// The FINISH banner sweeps in on a checkered band, then the accuracy counts up. Original art: a band and letters, nothing else.
private struct MoldFinish: View {
    let game: MoldGame
    let state: MoldViewState
    let result: MoldResult
    let reduceMotion: Bool
    @State private var shown = 0
    @State private var bannerIn = false
    @State private var scoreIn = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            VStack(spacing: 18) {
                banner
                    .offset(x: bannerIn ? 0 : -900)
                    .rotationEffect(.degrees(-4))
                VStack(spacing: 10) {
                    Text("\(shown)%")
                        .font(.system(size: 76, weight: .heavy, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(value: Double(shown)))
                    Text("accuracy").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Shape \(Int((result.score.shape * 100).rounded()))% · Outline \(Int((result.score.outline * 100).rounded()))%\(timeText)")
                        .font(.callout).foregroundStyle(.secondary)
                    summary
                    buttons.padding(.top, 6)
                }
                .padding(.horizontal, 28).padding(.vertical, 20)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .opacity(scoreIn ? 1 : 0)
            }
        }
        .task(id: result) { await play() }
        .onChange(of: state.continueRequests) { primary() }
    }

    private var timeText: String {
        guard case .daily = game.mode, result.timeLeft > 0 else { return "" }
        return " · \(Int(result.timeLeft.rounded(.down))) s left"
    }

    private var banner: some View {
        HStack(spacing: 0) {
            MoldCheckers().frame(width: 70)
            Text("FINISH")
                .font(.system(size: 72, weight: .black, design: .rounded))
                .italic()
                .kerning(6)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 0, x: 4, y: 4)
                .padding(.horizontal, 26)
            MoldCheckers().frame(width: 70)
        }
        .frame(height: 100)
        .background(LinearGradient(colors: [Color(red: 0.98, green: 0.36, blue: 0.24), Color(red: 0.69, green: 0.24, blue: 0.79)], startPoint: .leading, endPoint: .trailing))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
        .accessibilityLabel("Finish")
    }

    @ViewBuilder private var summary: some View {
        if let daily = game.currentDaily {
            if daily.isDone {
                Text("Today’s Daily: \(daily.points) of \(daily.possible)").font(.title3.weight(.bold))
                let streak = game.streak
                if streak > 1 { Text("\(streak)-day streak").font(.callout.weight(.semibold)).foregroundStyle(PanelID.mold.tint) }
            } else {
                Text("\(daily.points) so far · shape \(daily.results.count + 1) of \(daily.shapes.count) next").font(.callout)
            }
        } else if let best = game.records.best(result.shape) {
            Text(best > result.points ? "Best on the \(result.shape.title.lowercased()): \(best)%" : "Your best on the \(result.shape.title.lowercased())")
                .font(.callout.weight(.semibold))
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 10) {
            Button("Home") { game.goHome() }
            if let daily = game.currentDaily {
                if !daily.isDone { Button("Next Shape") { game.startDaily() } }
            } else {
                Button("Again") { game.startEndless(result.shape) }
                Button("Next Shape") { game.startEndless() }
            }
        }
        .controlSize(.large)
    }

    private func primary() {
        if let daily = game.currentDaily {
            if daily.isDone { game.goHome() } else { game.startDaily() }
        } else {
            game.startEndless()
        }
    }

    private func play() async {
        let points = result.points
        guard !reduceMotion else {
            (bannerIn, scoreIn, shown) = (true, true, points)
            return
        }
        (bannerIn, scoreIn, shown) = (false, false, 0)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { bannerIn = true }
        try? await Task.sleep(for: .milliseconds(550))
        withAnimation(.easeOut(duration: 0.25)) { scoreIn = true }
        // Counts up over about a second, quicker toward the end.
        let steps = 30
        for step in 1...steps {
            try? await Task.sleep(for: .milliseconds(35))
            if Task.isCancelled { return }
            let t = Double(step) / Double(steps)
            withAnimation(.linear(duration: 0.03)) { shown = Int((Double(points) * (1 - (1 - t) * (1 - t))).rounded()) }
        }
    }
}

/// A checkered strip, black and white.
private struct MoldCheckers: View {
    var body: some View {
        Canvas { context, size in
            let side = size.height / 5
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            for row in 0..<5 {
                for column in 0..<Int((size.width / side).rounded(.up)) where (row + column) % 2 == 0 {
                    context.fill(Path(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)), with: .color(.black))
                }
            }
        }
    }
}
