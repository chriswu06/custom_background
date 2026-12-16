import Foundation

/// Clay, or a target, as a cube of small cells, each holding how much clay is there: 0 none, 255 full, solid from `solid` up.
/// Positions are in cells: x to the right, y up, z toward the viewer; the turntable's top is at y = `floor`.
/// Everything that changes clay works in whole numbers, so a replay of the same strokes gives the same clay on every system.
public struct MoldGrid: Equatable, Sendable {
    /// Cells on each side. The spec suggests 64; 48 keeps a round smooth on a laptop and still shows a cat's ears.
    public static let size = 48
    /// The lowest cell clay can be in: the turntable's top.
    public static let floor = 2
    /// The middle of the turntable, across and from front to back.
    public static let middle = Double(size - 1) / 2
    /// The amount from which a cell counts as clay.
    public static let solid: UInt8 = 128

    public private(set) var cells: [UInt8]

    public init() { cells = [UInt8](repeating: 0, count: Self.size * Self.size * Self.size) }

    @inline(__always) static func index(_ x: Int, _ y: Int, _ z: Int) -> Int { x + size * (y + size * z) }

    public subscript(x: Int, y: Int, z: Int) -> UInt8 {
        get {
            guard (0..<Self.size).contains(x), (0..<Self.size).contains(y), (0..<Self.size).contains(z) else { return 0 }
            return cells[Self.index(x, y, z)]
        }
        set { cells[Self.index(x, y, z)] = newValue }
    }

    public func isSolid(_ x: Int, _ y: Int, _ z: Int) -> Bool { self[x, y, z] >= Self.solid }

    /// Solid cells: the clay's volume.
    public var volume: Int { cells.reduce(0) { $0 + ($1 >= Self.solid ? 1 : 0) } }

    /// Cells a shape holds, from eight points in each cell, so that its edge is soft where it crosses a cell.
    public init(shape contains: (Double, Double, Double) -> Bool) {
        self.init()
        let n = Self.size
        for z in 1..<(n - 1) {
            for y in Self.floor..<(n - 1) {
                for x in 1..<(n - 1) {
                    var inside = 0
                    for corner in 0..<8 {
                        let px = Double(x) + (corner & 1 == 0 ? -0.25 : 0.25)
                        let py = Double(y) + (corner & 2 == 0 ? -0.25 : 0.25)
                        let pz = Double(z) + (corner & 4 == 0 ? -0.25 : 0.25)
                        if contains(px, py, pz) { inside += 1 }
                    }
                    // Half the points or more: solid.
                    cells[Self.index(x, y, z)] = UInt8(min(255, inside * 32))
                }
            }
        }
    }

    /// A ball resting on the turntable in its middle, of `volume` cells or just over.
    public static func ball(volume: Int) -> MoldGrid { blob(volume: volume, height: 16) }

    /// What every round starts from: a lump of clay as wide as a ball and three fifths as high, of `volume` cells or just over.
    /// Not a ball, which would match the ball before it's touched.
    public static func lump(volume: Int) -> MoldGrid { blob(volume: volume, height: 10) }

    /// A ball squashed to `height` sixteenths of its width.
    private static func blob(volume: Int, height: Int) -> MoldGrid {
        // The radius in sixteenths of a cell: the smallest even one from 18 up to the largest that fits, halving the range each
        // time, as a blob holds more as it grows. No rounding of a cube root decides it.
        var low = 9, high = 8 * (size / 2 - 2)
        while low < high {
            let half = (low + high) / 2
            if Self.blob(radius: half * 2, height: height).volume >= volume { high = half } else { low = half + 1 }
        }
        return Self.blob(radius: low * 2, height: height)
    }

    private static func blob(radius: Int, height: Int) -> MoldGrid {
        var grid = MoldGrid()
        let r = Double(radius) / 16, squash = Double(height) / 16
        let centerY = Double(floor) - 0.5 + r * squash
        for z in 1..<(size - 1) {
            for y in floor..<(size - 1) {
                for x in 1..<(size - 1) {
                    let dx = Double(x) - middle, dy = (Double(y) - centerY) / squash, dz = Double(z) - middle
                    let depth = r - (dx * dx + dy * dy + dz * dz).squareRoot()
                    // A soft edge one cell wide, so the surface is smooth.
                    grid.cells[index(x, y, z)] = UInt8(max(0, min(255, Int((depth * 128).rounded(.down)) + 128)))
                }
            }
        }
        return grid
    }

    /// Changes the clay by one stroke. Each cell near the stroke takes the clay from where the stroke moved it from, less the further
    /// from the stroke's middle it is: a stroke that moves outward draws clay out, one that moves inward presses it in.
    public mutating func apply(_ stroke: MoldStroke) {
        let r = stroke.tool.radius, r2 = r * r
        let move = stroke.limitedMove
        let low = (x: Self.floorDiv(stroke.x - r, 16), y: Self.floorDiv(stroke.y - r, 16), z: Self.floorDiv(stroke.z - r, 16))
        let high = (x: Self.floorDiv(stroke.x + r, 16) + 1, y: Self.floorDiv(stroke.y + r, 16) + 1, z: Self.floorDiv(stroke.z + r, 16) + 1)
        let before = self
        for z in max(1, low.z)...min(Self.size - 2, high.z) {
            for y in max(Self.floor, low.y)...min(Self.size - 2, high.y) {
                for x in max(1, low.x)...min(Self.size - 2, high.x) {
                    let dx = x * 16 - stroke.x, dy = y * 16 - stroke.y, dz = z * 16 - stroke.z
                    let d2 = dx * dx + dy * dy + dz * dz
                    guard d2 < r2 else { continue }
                    // (1 − d²/r²)², in 4096ths.
                    let t = 4096 - d2 * 4096 / r2
                    let weight = t * t / 4096
                    let from = (x: x * 16 - move.x * weight / 4096, y: y * 16 - move.y * weight / 4096, z: z * 16 - move.z * weight / 4096)
                    cells[Self.index(x, y, z)] = before.sample(from.x, from.y, from.z)
                }
            }
        }
    }

    /// The clay at a point given in sixteenths of a cell, between the eight cells around it.
    func sample(_ x: Int, _ y: Int, _ z: Int) -> UInt8 {
        let ix = Self.floorDiv(x, 16), iy = Self.floorDiv(y, 16), iz = Self.floorDiv(z, 16)
        let fx = x - ix * 16, fy = y - iy * 16, fz = z - iz * 16
        var total = 0
        for corner in 0..<8 {
            let cx = corner & 1, cy = (corner >> 1) & 1, cz = (corner >> 2) & 1
            let wx = cx == 1 ? fx : 16 - fx, wy = cy == 1 ? fy : 16 - fy, wz = cz == 1 ? fz : 16 - fz
            total += Int(self[ix + cx, iy + cy, iz + cz]) * wx * wy * wz
        }
        return UInt8(min(255, total / 4096))
    }

    static func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }

    /// A short code for the clay, the same on every system for the same cells.
    public var fingerprint: UInt64 {
        // FNV-1a.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for cell in cells {
            hash ^= UInt64(cell)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

/// One step of a gesture, in sixteenths of a cell: where it touches the clay, and how far it moves it.
public struct MoldStroke: Codable, Hashable, Sendable {
    public enum Tool: String, Codable, CaseIterable, Sendable {
        /// Presses the surface in where it is dragged.
        case push
        /// Draws a point out of the clay.
        case pinch
        /// Pulls a whole side longer.
        case stretch

        /// How far from the middle of a stroke the clay moves, in sixteenths of a cell.
        public var radius: Int {
            switch self {
            case .push: 56
            case .pinch: 40
            case .stretch: 144
            }
        }

        public var title: String {
            switch self {
            case .push: "Push"
            case .pinch: "Pinch"
            case .stretch: "Stretch"
            }
        }
    }

    public var tool: Tool
    public var x, y, z: Int
    public var dx, dy, dz: Int

    public init(tool: Tool, x: Int, y: Int, z: Int, dx: Int, dy: Int, dz: Int) {
        self.tool = tool
        self.x = x
        self.y = y
        self.z = z
        self.dx = dx
        self.dy = dy
        self.dz = dz
    }

    /// At most two cells a step: a fast drag becomes several steps, not a tear.
    public static let longestMove = 32

    var limitedMove: (x: Int, y: Int, z: Int) {
        // Far past any drag, and small enough that the squares can't overflow.
        let dx = max(-65536, min(65536, dx)), dy = max(-65536, min(65536, dy)), dz = max(-65536, min(65536, dz))
        let length2 = dx * dx + dy * dy + dz * dz
        let longest = Self.longestMove
        guard length2 > longest * longest else { return (dx, dy, dz) }
        // Scaled down in whole numbers: the length's square root, found without floating point.
        let length = Self.squareRoot(length2)
        return (dx * longest / length, dy * longest / length, dz * longest / length)
    }

    /// The whole-number square root, rounded down (Newton's method).
    static func squareRoot(_ n: Int) -> Int {
        guard n > 1 else { return n }
        var x = n, y = (n + 1) / 2
        while y < x {
            x = y
            y = (x + n / x) / 2
        }
        return x
    }
}
