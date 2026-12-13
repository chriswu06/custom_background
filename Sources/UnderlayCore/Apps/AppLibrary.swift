import Foundation
import Observation

public enum AppAction: Sendable { case open, reveal }

/// Opens apps and shows them in Finder.
public struct AppOpener {
    /// What to say meanwhile, such as "Opening Mail…".
    let progress: @MainActor (AppAction, InstalledApp) -> String
    /// Returns once it is done. The error says what went wrong.
    let perform: @MainActor (AppAction, InstalledApp) async throws -> Void

    public init(progress: @escaping @MainActor (AppAction, InstalledApp) -> String,
                perform: @escaping @MainActor (AppAction, InstalledApp) async throws -> Void) {
        self.progress = progress
        self.perform = perform
    }
}

/// The installed apps, the search through them and the selected one.
@MainActor @Observable
public final class AppLibrary {
    /// The apps that match `query`, best first.
    public private(set) var results: [InstalledApp] = []
    public private(set) var selection: InstalledApp.ID?
    /// False until the apps are known.
    public private(set) var hasScanned = false
    /// What is being opened right now.
    public private(set) var progress: String?
    /// Why the last app could not be opened.
    public private(set) var problem: String?
    /// How many apps the grid shows side by side.
    @ObservationIgnored public var columns = 1

    public var query = "" {
        didSet {
            guard query != oldValue else { return }
            problem = nil
            selection = nil
            updateResults()
        }
    }

    private var apps: [InstalledApp] = []
    /// Identifiers and paths.
    private var running: Set<String> = []

    @ObservationIgnored private let scan: @MainActor () async -> [InstalledApp]
    @ObservationIgnored private let opener: AppOpener
    @ObservationIgnored private let leave: () -> Void
    @ObservationIgnored private(set) var scanning: Task<Void, Never>?
    @ObservationIgnored private var needsScan = false
    /// The app that `progress` is about.
    @ObservationIgnored private var opening: InstalledApp.ID?

    /// - Parameter leave: Leaves Front, so that what was opened is in view.
    public init(scan: @escaping @MainActor () async -> [InstalledApp], opener: AppOpener, leave: @escaping () -> Void) {
        self.scan = scan
        self.opener = opener
        self.leave = leave
    }

    // MARK: The list

    /// Looks for installed and removed apps. During a scan it makes sure that another one follows.
    public func rescan() {
        needsScan = true
        guard scanning == nil else { return }
        scanning = Task {
            while needsScan {
                needsScan = false
                let found = await scan()
                if found != apps || !hasScanned {
                    apps = found
                    hasScanned = true
                    updateResults()
                }
            }
            scanning = nil
        }
    }

    /// While searching, something is always selected if it can be.
    private func updateResults() {
        results = AppSearch.results(for: query, in: apps)
        if selectedApp == nil { selection = query.isEmpty ? nil : results.first?.id }
    }

    /// Takes the identifiers and paths of everything that runs.
    public func setRunning(_ ids: Set<String>) {
        if ids != running { running = ids }
    }

    public func isRunning(_ app: InstalledApp) -> Bool { running.contains(app.id) }

    // MARK: Selection

    public var selectedApp: InstalledApp? { results.first { $0.id == selection } }

    func select(_ app: InstalledApp) { selection = app.id }

    /// Without a selection this selects the first app.
    public func moveSelection(byRows rows: Int) {
        guard let index = results.firstIndex(where: { $0.id == selection }) else {
            selection = results.first?.id
            return
        }
        let target = index + rows * columns
        if results.indices.contains(target) {
            selection = results[target].id
        } else if target > index, index / columns < (results.count - 1) / columns {
            selection = results.last?.id // the last row is shorter
        }
    }

    public nonisolated static func columns(width: Double, tile: Double, spacing: Double) -> Int {
        max(1, Int((width + spacing) / (tile + spacing)))
    }

    // MARK: Opening

    public func perform(_ action: AppAction, _ app: InstalledApp) async {
        // A first start can take a while; a second click must not count as another wish.
        guard opening != app.id else { return }
        problem = nil
        opening = app.id
        progress = opener.progress(action, app)
        defer {
            if opening == app.id { (opening, progress) = (nil, nil) }
        }
        do {
            try await opener.perform(action, app)
            if action == .open { query = "" }
            leave()
        } catch {
            let failure = action == .open ? "couldn’t be opened" : "couldn’t be shown in Finder"
            problem = "\(app.name) \(failure). \(error.localizedDescription)"
            rescan() // it may be gone
        }
    }

    public func dismissProblem() { problem = nil }
}
