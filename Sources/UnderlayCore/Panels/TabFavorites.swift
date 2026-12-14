import Foundation
import Observation

/// The wheel's tabs and how often each tab is used. Every change is saved.
@MainActor @Observable
public final class TabFavorites {
    public private(set) var wheel: TabWheel

    /// The tabs that are turned on, in the order of their icons.
    @ObservationIgnored private var row: [PanelID]
    @ObservationIgnored private var usage: TabUsage
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let now: () -> Date

    public init(settings: AppSettings, row: [PanelID], now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.row = row
        self.now = now
        wheel = settings.tabWheel
        usage = settings.tabUsage
        refresh()
    }

    /// Follows tabs being turned on, turned off or moved.
    public func use(row: [PanelID]) {
        self.row = row
        refresh()
    }

    /// Brings the wheel up to date before it is shown.
    public func refresh() { change { _ in } }

    /// `id` was on screen long enough to count.
    public func visit(_ id: PanelID) {
        usage.visit(id, at: now())
        settings.tabUsage = usage
    }

    /// Every tab, those used last first.
    public var paletteTabs: [PanelID] { usage.lastUsed(of: row) }

    // MARK: Changes by the user

    public func isPinned(_ id: PanelID) -> Bool { wheel.pinned.contains(id) }

    /// Pins `id`. On a full wheel `other` says which tab it replaces.
    public func add(_ id: PanelID, inPlaceOf other: PanelID? = nil) {
        let ranking = ranking
        change { $0.pin(id, inPlaceOf: other, ranking: ranking) }
    }

    public func remove(_ id: PanelID) { change { $0.remove(id) } }

    public func togglePin(_ id: PanelID) {
        if isPinned(id) { change { $0.unpin(id) } } else { add(id) }
    }

    public func swap(_ one: PanelID, _ other: PanelID) { change { $0.swap(one, other) } }

    private var ranking: [PanelID] { usage.mostUsed(of: row) }

    private func change(_ body: (inout TabWheel) -> Void) {
        var changed = wheel
        body(&changed)
        changed.update(ranking: ranking, today: taskDate(now(), in: .current))
        guard changed != wheel else { return }
        wheel = changed
        settings.tabWheel = changed
    }
}
