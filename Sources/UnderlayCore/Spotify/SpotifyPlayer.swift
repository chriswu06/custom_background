import Foundation
import Observation

/// What is playing, and the controls for it. Music on this Mac comes from the Spotify app; the Web API is
/// asked only about music that plays elsewhere, and whether this Mac repeats the list or the song.
@MainActor @Observable
public final class SpotifyPlayer {
    public enum Source: Equatable, Sendable { case app, web }

    public private(set) var playback: SpotifyPlayback?
    /// Where `playback` comes from and commands go.
    public private(set) var source: Source?
    public private(set) var appStatus = SpotifyAppStatus.closed
    /// False if macOS doesn't let Underlay control the Spotify app.
    public private(set) var isPermitted = true
    /// True once it is known what is playing.
    public private(set) var hasLooked = false
    /// The app is being started, out of sight, because nothing else can play.
    public private(set) var isStartingApp = false

    /// Called when another song starts.
    @ObservationIgnored var onItemChange: (() -> Void)?

    @ObservationIgnored let feedback: SpotifyFeedback
    @ObservationIgnored private let app: any SpotifyAppControl
    @ObservationIgnored private let session: SpotifySession
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void

    /// How often the app's position is compared with the one counted here.
    private static let readingPause = Duration.seconds(5)
    private static let webPause: TimeInterval = 10
    /// Spotify's limits aren't public, so never ask more often than this.
    private static let shortestWebPause: TimeInterval = 5

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var refreshAgain = false
    /// Bumped by every command, so that a reading from before it is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var commandsUnderWay = 0
    /// True if the Web API is to be asked even though nothing is known to play elsewhere.
    @ObservationIgnored private var wantsWeb = true
    @ObservationIgnored private var nextWebReading = Date.distantPast
    /// What the Web API said about repeating on this Mac, and what the app said then.
    @ObservationIgnored private var webRepeat: (mode: SpotifyRepeat, app: SpotifyRepeat)?
    @ObservationIgnored private var nextRepeatReading = Date.distantPast
    /// The Web API refused to repeat one song, for example without Premium.
    @ObservationIgnored private var cannotRepeatSong = false
    @ObservationIgnored private var lastAppItem: SpotifyItem?
    @ObservationIgnored private var lastCommand: Task<Void, Never>?
    @ObservationIgnored private var volumeTask: Task<Void, Never>?

    public init(app: any SpotifyAppControl, session: SpotifySession, feedback: SpotifyFeedback, now: @escaping () -> Date = Date.init,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.app = app
        self.session = session
        self.feedback = feedback
        self.now = now
        self.sleep = sleep
    }

    /// Seconds into the song right now.
    public var position: Double { playback?.position(at: now()) ?? 0 }

    // MARK: Reading

    /// Follows the music while the panel is on screen.
    public func start() {
        guard loop == nil else { return }
        wantsWeb = true
        loop = Task { [weak self, sleep] in
            while !Task.isCancelled {
                await self?.refresh()
                do { try await sleep(Self.readingPause) } catch { return }
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    /// Looks everywhere, also where nothing was playing before.
    public func check() async {
        wantsWeb = true
        await refresh()
    }

    /// Reads the app and, if it is silent and there is a reason to, the Web API.
    public func refresh() async {
        guard !isRefreshing else { return refreshAgain = true }
        isRefreshing = true
        repeat {
            refreshAgain = false
            await read()
        } while refreshAgain
        isRefreshing = false
    }

    private func read() async {
        // Spotify may still tell how it was before; the last command is followed by a reading of its own.
        guard commandsUnderWay == 0 else { return }
        let started = generation
        let wasPlayingHere = source == .app && playback?.isPlaying == true
        var status = app.status()
        var here: SpotifyPlayback?
        var isPermitted = isPermitted
        if status == .running {
            do {
                here = try await app.playback(known: lastAppItem)
                isPermitted = true
            } catch SpotifyAppError.notPermitted {
                isPermitted = false
            } catch SpotifyAppError.closed {
                status = .closed
            } catch {
                if started == generation, !(error is CancellationError) { feedback.fail(error, whileReading: true) }
                return
            }
        }
        guard started == generation else { return }
        appStatus = status
        self.isPermitted = isPermitted
        if let item = here?.item { lastAppItem = item }
        if var playing = here, playing.isPlaying {
            playing.repeats = await repeats(playing)
            if started == generation { show(playing, .app) }
            return
        }
        if wasPlayingHere { wantsWeb = true } // it may have moved to another device

        guard let service = session.service else { return show(here, here == nil ? nil : .app) }
        let playsElsewhere = source == .web && playback?.isPlaying == true
        guard wantsWeb || (playsElsewhere && now() >= nextWebReading) else {
            if source != .web { show(here, here == nil ? nil : .app) }
            return
        }
        wantsWeb = false
        nextWebReading = now() + Self.shortestWebPause
        do {
            let elsewhere = try await service.playback()
            guard started == generation else { return wantsWeb = true }
            nextWebReading = nextReading(after: elsewhere)
            let usesWeb = elsewhere?.isPlaying == true || (here == nil && elsewhere != nil)
            show(usesWeb ? elsewhere : here, usesWeb ? .web : here == nil ? nil : .app)
        } catch {
            session.handle(error)
            guard started == generation else { return }
            show(here, here == nil ? nil : .app)
            if here == nil { feedback.fail(error, whileReading: true) }
        }
    }

    /// The app tells only whether it repeats. Whether that is the song, and not the list, only the Web API knows.
    private func repeats(_ here: SpotifyPlayback) async -> SpotifyRepeat {
        guard let service = session.service else { return here.repeats }
        if now() >= nextRepeatReading || webRepeat.map({ $0.app != here.repeats }) == true {
            nextRepeatReading = now() + Self.webPause
            webRepeat = nil
            do {
                if let web = try await service.playback(), let item = web.item, item.uri == here.item?.uri || item.name == here.item?.name {
                    webRepeat = (web.repeats, here.repeats)
                }
            } catch { session.handle(error) }
        }
        return webRepeat?.mode ?? here.repeats
    }

    /// Every ten seconds, or sooner if the song ends before that.
    private func nextReading(after playback: SpotifyPlayback?) -> Date {
        let rest = (playback?.item?.duration).map { $0 - (playback?.position(at: now()) ?? 0) + 1 } ?? Self.webPause
        return now() + min(Self.webPause, max(Self.shortestWebPause, rest))
    }

    private func show(_ playback: SpotifyPlayback?, _ source: Source?) {
        var playback = playback
        if volumeTask != nil { playback?.volume = self.playback?.volume } // the wheel is still turning
        let isOther = self.playback?.item?.uri != playback?.item?.uri
        self.playback = playback
        self.source = source
        hasLooked = true
        feedback.readingWorked()
        if isOther { onItemChange?() }
    }

    // MARK: Controls

    public func allows(_ limit: SpotifyLimits) -> Bool { playback.map { $0.limits.isDisjoint(with: limit) } ?? false }

    public func togglePlay() {
        guard !isStartingApp else { return }
        guard playback != nil else { return send(.resume) }
        guard allows(.playPause) else { return }
        let isPlaying = playback?.isPlaying == true
        send(isPlaying ? .pause : .resume)
    }

    public func next() { if allows(.next) { send(.next) } }
    public func previous() { if allows(.previous) { send(.previous) } }
    public func toggleShuffle() { if let playback, allows(.shuffle) { send(.shuffle(!playback.isShuffling)) } }

    public func cycleRepeat() {
        guard let playback, allows(.repeat) else { return }
        let next: SpotifyRepeat = switch playback.repeats {
        case .off: .context
        // The app's scripting knows only on and off.
        case .context: source == .web || (session.service != nil && !cannotRepeatSong) ? .track : .off
        case .track: .off
        }
        send(.repeats(next))
    }

    public func seek(to seconds: Double) {
        guard let duration = playback?.item?.duration, allows(.seek) else { return }
        send(.seek(min(max(0, seconds), duration)))
    }

    public func skip(by seconds: Double) { seek(to: position + seconds) }

    public func changeVolume(by amount: Int) { if let volume = playback?.volume { setVolume(volume + amount) } }

    /// Shows at once; only the value the wheel comes to rest at is sent.
    public func setVolume(_ percent: Int) {
        guard playback?.volume != nil, allows(.volume) else { return }
        playback?.volume = min(max(0, percent), 100)
        generation += 1
        volumeTask?.cancel()
        volumeTask = Task { [sleep, pause = source == .web ? Duration.milliseconds(400) : .milliseconds(120)] in
            do { try await sleep(pause) } catch { return }
            guard !Task.isCancelled else { return }
            volumeTask = nil
            if let volume = playback?.volume { send(.volume(volume)) }
        }
    }

    public func play(_ request: SpotifyPlayRequest) { send(.play(request)) }

    // MARK: Sending

    private func send(_ command: SpotifyCommand) {
        generation += 1
        commandsUnderWay += 1
        let hadNothing = playback == nil
        apply(command)
        let route = routes(for: command)
        let previous = lastCommand
        lastCommand = Task {
            await previous?.value // in the order they were given
            var failure: (any Error)?
            for source in route {
                do {
                    switch source {
                    case .app: try await app.perform(command)
                    case .web: try await session.service?.perform(command)
                    }
                    feedback.dismiss()
                    if case .repeats = command { nextRepeatReading = .distantPast }
                    return await readBack(from: source)
                } catch {
                    session.handle(error)
                    if command == .repeats(.track) { cannotRepeatSong = true }
                    failure = failure ?? error
                }
            }
            if needsApp(for: command, after: failure, hadNothing: hadNothing) {
                do {
                    try await startApp(with: command)
                    feedback.dismiss()
                    return await readBack(from: .app)
                } catch {
                    failure = error
                }
            }
            feedback.fail(failure ?? SpotifyError.noDevice)
            await readBack(from: route.last ?? .app)
        }
    }

    /// Whether this should play on this Mac because no device elsewhere takes it. One that does keeps the music.
    private func needsApp(for command: SpotifyCommand, after failure: (any Error)?, hadNothing: Bool) -> Bool {
        switch command {
        case .resume, .play: break
        default: return false
        }
        guard app.status() != .notInstalled else { return false }
        switch failure {
        case nil: return true // there was nowhere to send it
        case let error as SpotifyError: return error == .noDevice || (error == .premiumNeeded && hadNothing)
        case let error as SpotifyAppError: return error == .closed
        default: return false
        }
    }

    /// An app that just started answers before it can play, so this repeats the command until it does.
    private func startApp(with command: SpotifyCommand) async throws {
        isStartingApp = true
        defer { isStartingApp = false }
        if app.status() == .closed { try await app.launch() }
        for _ in 0..<12 {
            do {
                try await app.perform(command)
                try await sleep(.seconds(1))
                if try await app.playback(known: lastAppItem)?.isPlaying == true { return }
            } catch let error as SpotifyAppError where error != .notPermitted {
                try await sleep(.seconds(1))
            }
        }
        throw command == .resume ? SpotifyAppError.nothingToPlay : .notAnswering
    }

    /// Where to send a command: the first that works.
    private func routes(for command: SpotifyCommand) -> [Source] {
        let hasApp = appStatus == .running && isPermitted, hasWeb = session.service != nil
        if case .repeats(let mode) = command, source == .app, hasWeb { return mode == .track ? [.web] : cannotRepeatSong ? [.app] : [.web, .app] }
        guard case .play(let request) = command else {
            if let source { return [source] }
            return hasApp ? [.app] : hasWeb ? [.web] : []
        }
        // Only the Web API can be given a list that has no address, such as Liked Songs.
        let prefersWeb = !request.following.isEmpty || (source == .web && playback?.isPlaying == true)
        return (prefersWeb ? [.web, .app] : [.app, .web]).filter { $0 == .app ? hasApp : hasWeb }
    }

    /// What the command will do, shown before Spotify has answered.
    private func apply(_ command: SpotifyCommand) {
        guard var shown = playback else { return }
        shown.position = position
        shown.readAt = now()
        switch command {
        case .resume: shown.isPlaying = true
        case .pause: shown.isPlaying = false
        case .seek(let seconds): shown.position = seconds
        case .shuffle(let isOn): shown.isShuffling = isOn
        case .repeats(let mode): shown.repeats = mode
        case .volume, .next, .previous, .play: break
        }
        playback = shown
    }

    /// Spotify needs a moment until it tells of the change.
    private func readBack(from source: Source) async {
        try? await sleep(source == .web ? .seconds(1) : .milliseconds(300))
        commandsUnderWay -= 1
        if source == .web { wantsWeb = true }
        Task { await refresh() }
    }
}
