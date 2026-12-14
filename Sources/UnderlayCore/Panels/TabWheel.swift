import Foundation

/// The favorite tabs on the wheel, each in a slice of its own. The user pins some; the others are the most used.
public struct TabWheel: Equatable, Sendable {
    public static let size = 8

    /// What is in each slice now, clockwise from the top. Empty ones are not drawn.
    private var slots = [PanelID?](repeating: nil, count: size)
    /// What the user keeps in each. A tab that is turned off keeps its place, which another one has meanwhile.
    private var pins = [PanelID?](repeating: nil, count: size)
    /// Taken off by the user, so they don't come back by themselves.
    private var removed: Set<PanelID> = []
    /// The day, as `YYYY-MM-DD`, on which the tabs without a pin were chosen last.
    private var chosenOn: String?

    public init() {}

    public var tabs: [PanelID] { slots.compactMap { $0 } }
    public var pinned: [PanelID] { pins.compactMap { $0 } }
    /// Every slice belongs to a pinned tab, so a new one has to replace one of them.
    public var isFull: Bool { !pins.contains(nil) }

    /// Fits the wheel to the tabs that are turned on, the most used first. What has no pin is chosen anew once a day.
    public mutating func update(ranking: [PanelID], today: String) {
        let isNewDay = chosenOn != today
        chosenOn = today
        for index in slots.indices {
            if let pin = pins[index], ranking.contains(pin) {
                slots[index] = pin
            } else if let tab = slots[index], !ranking.contains(tab) || pins.contains(tab) {
                slots[index] = nil
            }
        }
        let free = slots.indices.filter { index in pins[index].map { !ranking.contains($0) } ?? true }
        let candidates = ranking.filter { !pins.contains($0) && !removed.contains($0) }
        let staying = isNewDay ? [] : candidates.filter(slots.contains)
        let wanted = (staying + candidates.filter { !staying.contains($0) }).prefix(free.count)
        for index in free { if let tab = slots[index], !wanted.contains(tab) { slots[index] = nil } }
        var new = wanted.filter { !slots.contains($0) }[...]
        for index in free where slots[index] == nil { slots[index] = new.popFirst() }
    }

    /// Keeps `id` on the wheel: where it is, or instead of the least used tab without a pin. Does nothing on a full
    /// wheel unless `other` says which pinned tab goes.
    public mutating func pin(_ id: PanelID, inPlaceOf other: PanelID? = nil, ranking: [PanelID]) {
        guard !pins.contains(id) else { return }
        let here = slots.firstIndex(of: id)
        let place: Int
        if let other {
            guard let index = pins.firstIndex(of: other) else { return }
            place = index
        } else if let here, pins[here] == nil {
            place = here
        } else {
            func rank(_ index: Int) -> Int { slots[index].flatMap(ranking.firstIndex) ?? ranking.count }
            guard let index = slots.indices.filter({ pins[$0] == nil }).max(by: { rank($0) < rank($1) }) else { return }
            place = index
        }
        removed.remove(id)
        if let here, here != place { slots[here] = other == nil ? slots[place] : nil }
        pins[place] = id
        slots[place] = id
    }

    /// Lets `id` stay only as long as it is among the most used.
    public mutating func unpin(_ id: PanelID) {
        if let index = pins.firstIndex(of: id) { pins[index] = nil }
    }

    /// Takes `id` off the wheel until it is pinned again.
    public mutating func remove(_ id: PanelID) {
        unpin(id)
        if let index = slots.firstIndex(of: id) { slots[index] = nil }
        removed.insert(id)
    }

    /// Swaps two tabs that are on the wheel, with their pins.
    public mutating func swap(_ one: PanelID, _ other: PanelID) {
        guard let a = slots.firstIndex(of: one), let b = slots.firstIndex(of: other) else { return }
        slots.swapAt(a, b)
        pins.swapAt(a, b)
    }
}

extension TabWheel: Codable {
    private enum CodingKeys: CodingKey { case slots, pins, removed, chosenOn }

    /// Names this version does not know are skipped.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func places(_ key: CodingKeys) throws -> [PanelID?] {
            let saved = try values.decode([String?].self, forKey: key).prefix(Self.size).map { $0.flatMap(PanelID.init(rawValue:)) }
            return saved + Array(repeating: nil, count: Self.size - saved.count)
        }
        slots = try places(.slots)
        pins = try places(.pins)
        removed = Set(try values.decode([String].self, forKey: .removed).compactMap(PanelID.init(rawValue:)))
        chosenOn = try values.decodeIfPresent(String.self, forKey: .chosenOn)
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(slots.map { $0?.rawValue }, forKey: .slots)
        try values.encode(pins.map { $0?.rawValue }, forKey: .pins)
        try values.encode(removed.map(\.rawValue).sorted(), forKey: .removed)
        try values.encodeIfPresent(chosenOn, forKey: .chosenOn)
    }
}
