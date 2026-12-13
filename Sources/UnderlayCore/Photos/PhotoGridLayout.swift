import CoreGraphics

/// Where the squares and titles of the grid are. Calculated per section rather than per item, so a huge
/// library costs no more than its number of days. The origin is at the top left.
public struct PhotoGridLayout: Equatable, Sendable {
    public static let spacing = 2.0
    public static let titleHeight = 34.0
    public static let sizes = 60.0...280.0
    /// Below this size the titles are months, since most days would not fill a row.
    public static let monthsBelow = 90.0

    public let sections: [PhotoSection]
    public let columns: Int
    /// The side of a square.
    public let side: Double
    public let height: Double
    private let margin: Double
    private let width: Double
    private let tops: [Double]

    /// - Parameter size: The least side of a square. They grow until the row is full.
    public init(sections: [PhotoSection], width: Double, size: Double, margin: Double = 0) {
        self.sections = sections
        self.margin = margin
        self.width = max(1, width - 2 * margin)
        columns = max(1, Int((self.width + Self.spacing) / (size + Self.spacing)))
        side = (self.width - Double(columns - 1) * Self.spacing) / Double(columns)
        var tops: [Double] = [], y = 0.0
        tops.reserveCapacity(sections.count)
        for section in sections {
            tops.append(y)
            let rows = (section.count + columns - 1) / columns
            y += Self.titleHeight + Double(rows) * (side + Self.spacing)
        }
        self.tops = tops
        height = y + margin
    }

    public var count: Int { sections.last?.range.upperBound ?? 0 }

    // MARK: Places

    public func titleFrame(ofSection section: Int) -> CGRect {
        CGRect(x: margin, y: tops[section], width: width, height: Self.titleHeight)
    }

    public func frame(of index: Int) -> CGRect {
        let section = self.section(of: index)
        let (row, column) = (index - sections[section].start).quotientAndRemainder(dividingBy: columns)
        return CGRect(x: margin + Double(column) * (side + Self.spacing),
                      y: tops[section] + Self.titleHeight + Double(row) * (side + Self.spacing), width: side, height: side)
    }

    public func section(of index: Int) -> Int {
        lastSection { sections[$0].start <= index }
    }

    /// The sections that show something between `top` and `bottom`.
    public func sections(from top: Double, to bottom: Double) -> Range<Int> {
        guard !sections.isEmpty, bottom > 0, top < height else { return 0..<0 }
        return lastSection { tops[$0] <= top }..<lastSection { tops[$0] < bottom } + 1
    }

    /// The items with a part between `top` and `bottom`.
    public func items(from top: Double, to bottom: Double) -> Range<Int> {
        let visible = sections(from: top, to: bottom)
        guard let first = visible.first, let last = visible.last else { return 0..<0 }
        let lower = firstItem(inSection: first, endingBelow: top)
        let upper = item(inSection: last, startingAtOrBelow: bottom)
        return lower..<max(lower, upper)
    }

    private func firstItem(inSection section: Int, endingBelow y: Double) -> Int {
        let row = Int(max(0, y - tops[section] - Self.titleHeight) / (side + Self.spacing))
        return min(sections[section].start + row * columns, sections[section].range.upperBound)
    }

    private func item(inSection section: Int, startingAtOrBelow y: Double) -> Int {
        let rows = ((y - tops[section] - Self.titleHeight) / (side + Self.spacing)).rounded(.up)
        return min(sections[section].start + Int(max(0, rows)) * columns, sections[section].range.upperBound)
    }

    /// The last section for which `isBefore` is true, which must be so for the first ones only.
    private func lastSection(where isBefore: (Int) -> Bool) -> Int {
        var low = 0, high = sections.count
        while high - low > 1 {
            let middle = (low + high) / 2
            if isBefore(middle) { low = middle } else { high = middle }
        }
        return low
    }

    // MARK: Keys

    /// The item one row further up or down in the same column, across titles, or the last one of a shorter
    /// row. The same item at either end.
    public func item(_ index: Int, movedByRows rows: Int) -> Int {
        var section = self.section(of: index)
        let (startRow, column) = (index - sections[section].start).quotientAndRemainder(dividingBy: columns)
        var row = startRow + rows
        while row < 0 {
            guard section > 0 else { return index }
            section -= 1
            row += rowCount(section)
        }
        while row >= rowCount(section) {
            guard section < sections.count - 1 else { return index }
            row -= rowCount(section)
            section += 1
        }
        return min(sections[section].start + row * columns + column, sections[section].range.upperBound - 1)
    }

    private func rowCount(_ section: Int) -> Int { (sections[section].count + columns - 1) / columns }
}

/// Remembers what is at the top of the grid, so that it is still there after the grid changed.
public struct PhotoGridAnchor: Equatable, Sendable {
    /// At the very bottom, where new photos appear.
    private let isAtEnd: Bool
    /// The first visible items, and how far each is below the top. More than one, because some may be gone.
    private let items: [(id: PhotoItem.ID, offset: Double)]
    private let top: Double

    public init(layout: PhotoGridLayout, list: any PhotoList, top: Double, visibleHeight: Double) {
        self.top = top
        isAtEnd = top + visibleHeight >= layout.height - 2
        let visible = layout.items(from: top, to: top + visibleHeight)
        // Whole ones first, since a small part of a row at the top is hardly noticed.
        let whole = visible.first { layout.frame(of: $0).minY >= top } ?? visible.lowerBound
        items = (whole..<max(whole, visible.upperBound)).prefix(40).map { (list.item(at: $0).id, layout.frame(of: $0).minY - top) }
    }

    public func top(in layout: PhotoGridLayout, list: any PhotoList, visibleHeight: Double) -> Double {
        let end = max(0, layout.height - visibleHeight)
        if isAtEnd { return end }
        for item in items {
            if let index = list.index(of: item.id), index < layout.count {
                return min(max(0, layout.frame(of: index).minY - item.offset), end)
            }
        }
        return min(top, end)
    }

    public static func == (a: PhotoGridAnchor, b: PhotoGridAnchor) -> Bool {
        a.isAtEnd == b.isAtEnd && a.top == b.top && a.items.elementsEqual(b.items, by: ==)
    }
}
