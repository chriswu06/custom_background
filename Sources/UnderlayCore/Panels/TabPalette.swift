/// The list of every tab, filtered while typing.
public struct TabPalette: Equatable, Sendable {
    private let tabs: [PanelID]
    private let current: PanelID?
    public private(set) var results: [PanelID] = []
    private var place = 0

    /// `tabs` with those used last first. `current` is the one on screen in Front; it stays in view, but the choice
    /// starts with the one before it.
    public init(tabs: [PanelID], current: PanelID?) {
        self.tabs = tabs.filter { $0 == current } + tabs.filter { $0 != current }
        self.current = current
        search()
    }

    public var query = "" { didSet { if query != oldValue { search() } } }

    /// What Return opens.
    public var choice: PanelID? { results.indices.contains(place) ? results[place] : nil }

    /// Past the end it goes on at the other one.
    public mutating func move(by steps: Int) {
        guard !results.isEmpty else { return }
        place = ((place + steps) % results.count + results.count) % results.count
    }

    private mutating func search() {
        results = AppSearch.results(for: query, in: tabs, name: \.title)
        place = results == tabs && results.count > 1 && results.first == current ? 1 : 0
    }
}
