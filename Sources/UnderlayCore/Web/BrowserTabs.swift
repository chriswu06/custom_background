import Foundation

/// The order of the Browser tab's tabs and which one is chosen, as in Safari: a new tab goes right after the chosen one, closing
/// the chosen one chooses its right neighbor, or else its left one. Two neighbors can be a pair, shown side by side: the strip,
/// the numbers and ⌃Tab count a pair as one place, and the chosen tab of a pair is its active side.
public struct TabOrder<ID: Hashable & Sendable>: Equatable, Sendable {
    /// Two tabs side by side, `first` on the left, right before `second` in the order. `divider` is the left side's share of the width.
    public struct Pair: Equatable, Sendable {
        public let first: ID
        public let second: ID
        /// The side last chosen, which the controls act on.
        public internal(set) var active: ID
        public internal(set) var divider: Double

        public init(first: ID, second: ID, active: ID, divider: Double) {
            self.first = first
            self.second = second
            self.active = active
            self.divider = divider
        }

        public func contains(_ id: ID) -> Bool { first == id || second == id }
        public func partner(of id: ID) -> ID? { id == first ? second : id == second ? first : nil }
    }

    /// What the strip shows.
    public enum Place: Equatable, Sendable {
        case single(ID), pair(Pair)

        /// The tab chosen when the place is.
        public var chosen: ID {
            switch self {
            case .single(let id): id
            case .pair(let pair): pair.active
            }
        }
    }

    /// No side narrower than this share of the width; the panel keeps each side at least 320 pt as well.
    public static var dividerRange: ClosedRange<Double> { 0.2...0.8 }

    public private(set) var ids: [ID] = []
    public private(set) var selected: ID?
    /// In the order of the strip.
    public private(set) var pairs: [Pair] = []

    public init() {}

    public var places: [Place] {
        var places: [Place] = []
        for id in ids {
            if let pair = pair(of: id) {
                if pair.first == id { places.append(.pair(pair)) }
            } else {
                places.append(.single(id))
            }
        }
        return places
    }

    public func pair(of id: ID) -> Pair? { pairs.first { $0.contains(id) } }

    /// Right after the chosen tab, or after its pair, and chosen.
    public mutating func add(_ id: ID) {
        let after = selected.map { pair(of: $0)?.second ?? $0 }
        let place = after.flatMap { ids.firstIndex(of: $0) }.map { $0 + 1 } ?? ids.endIndex
        ids.insert(id, at: place)
        selected = id
    }

    /// A new tab on the right of the chosen one, paired with it, and chosen. Not beside a tab that is already paired.
    @discardableResult public mutating func addBeside(_ id: ID) -> Bool {
        guard let chosen = selected, pair(of: chosen) == nil, !ids.contains(id), let index = ids.firstIndex(of: chosen) else { return false }
        ids.insert(id, at: index + 1)
        pairs.append(Pair(first: chosen, second: id, active: id, divider: 0.5))
        sortPairs()
        selected = id
        return true
    }

    /// Moves `id` to the right of `other` and pairs them. The choice stays.
    @discardableResult public mutating func pair(_ id: ID, beside other: ID) -> Bool {
        guard id != other, ids.contains(id), ids.contains(other), pair(of: id) == nil, pair(of: other) == nil else { return false }
        ids.removeAll { $0 == id }
        ids.insert(id, at: ids.firstIndex(of: other)! + 1)
        pairs.append(Pair(first: other, second: id, active: selected == id ? id : other, divider: 0.5))
        sortPairs()
        return true
    }

    /// Both tabs stay, apart.
    public mutating func separate(_ id: ID) { pairs.removeAll { $0.contains(id) } }

    public mutating func setDivider(_ fraction: Double, for id: ID) {
        guard let index = pairs.firstIndex(where: { $0.contains(id) }) else { return }
        pairs[index].divider = min(max(fraction, Self.dividerRange.lowerBound), Self.dividerRange.upperBound)
    }

    public mutating func select(_ id: ID) {
        guard ids.contains(id) else { return }
        selected = id
        if let index = pairs.firstIndex(where: { $0.contains(id) }) { pairs[index].active = id }
    }

    /// Closing one side of a pair leaves the other as a normal tab, chosen if the closed one was.
    public mutating func remove(_ id: ID) {
        guard let index = ids.firstIndex(of: id) else { return }
        let partner = pair(of: id)?.partner(of: id)
        separate(id)
        ids.remove(at: index)
        guard selected == id else { return }
        selected = partner ?? (ids.isEmpty ? nil : ids[min(index, ids.count - 1)])
    }

    /// ⌘1 to ⌘8 choose by place, ⌘9 the last, as in every browser.
    public func id(forNumber number: Int) -> ID? {
        let places = places
        guard (1...9).contains(number), !places.isEmpty else { return nil }
        return number == 9 ? places.last?.chosen : places.indices.contains(number - 1) ? places[number - 1].chosen : nil
    }

    /// The place beside the chosen one, wrapping around: ⌃Tab and ⌃⇧Tab.
    public func neighbor(after: Bool) -> ID? {
        let places = places
        guard let selected, let index = places.firstIndex(where: { place in
            if case .pair(let pair) = place { pair.contains(selected) } else { place.chosen == selected }
        }), places.count > 1 else { return nil }
        return places[(index + (after ? 1 : places.count - 1)) % places.count].chosen
    }

    private mutating func sortPairs() {
        let ids = ids
        pairs.sort { (ids.firstIndex(of: $0.first) ?? 0) < (ids.firstIndex(of: $1.first) ?? 0) }
    }
}

/// The addresses of recently closed tabs, newest last, for ⌘⇧T. Kept only while Underlay runs.
public struct ClosedTabs: Equatable, Sendable {
    public static let limit = 20
    public private(set) var addresses: [URL] = []

    public init() {}

    public mutating func push(_ url: URL) {
        addresses.append(url)
        if addresses.count > Self.limit { addresses.removeFirst(addresses.count - Self.limit) }
    }

    public mutating func pop() -> URL? { addresses.popLast() }

    public mutating func removeAll() { addresses = [] }
}

/// The tabs open when Underlay quits, for the next start: each one's address and title, which was chosen, and which are side by side.
/// No history.
public struct SavedTabs: Codable, Equatable, Sendable {
    public struct Tab: Codable, Equatable, Sendable {
        public let address: URL
        public let title: String

        public init(address: URL, title: String) {
            self.address = address
            self.title = title
        }
    }

    /// The tab at `first` and the one after it, side by side.
    public struct Pair: Codable, Equatable, Sendable {
        public let first: Int
        public let divider: Double

        public init(first: Int, divider: Double) {
            self.first = first
            self.divider = divider
        }
    }

    public static let limit = 100
    public private(set) var tabs: [Tab]
    public private(set) var selected: Int?
    /// Missing in lists saved before pairs, which older versions read without them.
    public private(set) var pairs: [Pair]

    /// Only web addresses are kept; titles are cut short. A pair keeps only if both of its tabs are kept and neither is in another pair.
    public init(tabs: [Tab], selected: Int?, pairs: [Pair] = []) {
        let isWeb = { (tab: Tab) in ["https", "http"].contains(tab.address.scheme?.lowercased()) }
        var newIndex: [Int: Int] = [:]
        var kept: [Tab] = []
        for (index, tab) in tabs.enumerated() where isWeb(tab) && kept.count < Self.limit {
            newIndex[index] = kept.count
            kept.append(Tab(address: tab.address, title: String(tab.title.prefix(200))))
        }
        self.tabs = kept
        self.selected = selected.flatMap { kept.isEmpty ? nil : min(max($0, 0), kept.count - 1) }
        var used: Set<Int> = []
        var keptPairs: [Pair] = []
        for pair in pairs {
            guard let first = newIndex[pair.first], newIndex[pair.first + 1] == first + 1, !used.contains(first), !used.contains(first + 1) else { continue }
            used.formUnion([first, first + 1])
            let range = TabOrder<Int>.dividerRange
            keptPairs.append(Pair(first: first, divider: pair.divider.isFinite ? min(max(pair.divider, range.lowerBound), range.upperBound) : 0.5))
        }
        self.pairs = keptPairs.sorted { $0.first < $1.first }
    }

    private enum CodingKeys: String, CodingKey { case tabs, selected, pairs }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(tabs: try container.decode([Tab].self, forKey: .tabs), selected: try container.decodeIfPresent(Int.self, forKey: .selected),
                  pairs: try container.decodeIfPresent([Pair].self, forKey: .pairs) ?? [])
    }

    /// Nothing, for anything that isn't a list saved by `data`.
    public init(_ data: Data?) {
        let read = data.flatMap { try? JSONDecoder().decode(SavedTabs.self, from: $0) }
        self.init(tabs: read?.tabs ?? [], selected: read?.selected, pairs: read?.pairs ?? [])
    }

    public var data: Data? { try? JSONEncoder().encode(self) }
}
