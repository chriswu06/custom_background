import Foundation

/// How often and in which order the tabs were used. Two numbers per tab are all that is kept.
public struct TabUsage: Codable, Equatable, Sendable {
    /// After this many days a visit counts half.
    private static let halfLife = 14.0

    /// By the tabs' saved names, so that one a newer version added is not lost.
    private var counts: [String: Double] = [:]
    /// The higher, the more recent.
    private var order: [String: Int] = [:]
    /// When `counts` was right.
    private var countedAt: Date?

    public init() {}

    public mutating func visit(_ id: PanelID, at now: Date) {
        if let countedAt {
            let days = max(0, now.timeIntervalSince(countedAt) / 86_400)
            counts = counts.mapValues { $0 * pow(0.5, days / Self.halfLife) }
        }
        countedAt = now
        counts[id.rawValue, default: 0] += 1
        order[id.rawValue] = (order.values.max() ?? 0) + 1
    }

    /// Equally used ones keep their order.
    public func mostUsed(of tabs: [PanelID]) -> [PanelID] { sorted(tabs) { counts[$0.rawValue] ?? 0 } }

    /// Those never used come last, in their order.
    public func lastUsed(of tabs: [PanelID]) -> [PanelID] { sorted(tabs) { Double(order[$0.rawValue] ?? 0) } }

    private func sorted(_ tabs: [PanelID], by value: (PanelID) -> Double) -> [PanelID] {
        let values = tabs.map(value)
        let places = tabs.indices.sorted { values[$0] == values[$1] ? $0 < $1 : values[$0] > values[$1] }
        return places.map { tabs[$0] }
    }
}
