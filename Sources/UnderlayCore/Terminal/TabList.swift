/// Tabs in order, one of them selected unless there are none.
public struct TabList<ID: Hashable & Sendable>: Equatable, Sendable {
    public private(set) var ids: [ID] = []
    public private(set) var selected: ID?

    public init() {}

    /// Adds a tab at the end and selects it.
    public mutating func add(_ id: ID) {
        ids.append(id)
        selected = id
    }

    /// The tab after a closed one takes its place, or the one before it at the end.
    public mutating func close(_ id: ID) {
        guard let index = ids.firstIndex(of: id) else { return }
        ids.remove(at: index)
        if selected == id { selected = ids.indices.contains(index) ? ids[index] : ids.last }
    }

    public mutating func select(_ id: ID) {
        if ids.contains(id) { selected = id }
    }

    /// Counted from 1.
    public mutating func select(number: Int) {
        if ids.indices.contains(number - 1) { selected = ids[number - 1] }
    }

    /// Goes `offset` tabs further, wrapping around.
    public mutating func step(_ offset: Int) {
        guard let selected, let index = ids.firstIndex(of: selected) else { return }
        self.selected = ids[((index + offset) % ids.count + ids.count) % ids.count]
    }
}
