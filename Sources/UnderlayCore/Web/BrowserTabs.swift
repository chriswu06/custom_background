import Foundation

/// The order of the Browser tab's tabs and which one is chosen, as in Safari: a new tab goes right after the chosen one, closing
/// the chosen one chooses its right neighbor, or else its left one.
public struct TabOrder<ID: Hashable & Sendable>: Equatable, Sendable {
    public private(set) var ids: [ID] = []
    public private(set) var selected: ID?

    public init() {}

    /// Right after the chosen tab, and chosen.
    public mutating func add(_ id: ID) {
        let place = selected.flatMap { ids.firstIndex(of: $0) }.map { $0 + 1 } ?? ids.endIndex
        ids.insert(id, at: place)
        selected = id
    }

    public mutating func select(_ id: ID) {
        if ids.contains(id) { selected = id }
    }

    public mutating func remove(_ id: ID) {
        guard let index = ids.firstIndex(of: id) else { return }
        ids.remove(at: index)
        guard selected == id else { return }
        selected = ids.isEmpty ? nil : ids[min(index, ids.count - 1)]
    }

    /// ⌘1 to ⌘8 choose by place, ⌘9 the last, as in every browser.
    public func id(forNumber number: Int) -> ID? {
        guard (1...9).contains(number), !ids.isEmpty else { return nil }
        return number == 9 ? ids.last : ids.indices.contains(number - 1) ? ids[number - 1] : nil
    }

    /// The tab beside the chosen one, wrapping around: ⌃Tab and ⌃⇧Tab.
    public func neighbor(after: Bool) -> ID? {
        guard let selected, let index = ids.firstIndex(of: selected), ids.count > 1 else { return nil }
        return ids[(index + (after ? 1 : ids.count - 1)) % ids.count]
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
