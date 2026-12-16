import Foundation

/// How much the shape part and the outline part count. 70 and 30 to start with; new weights come with a new season.
public struct MoldWeights: Codable, Equatable, Sendable {
    public var shape: Int
    public var outline: Int

    public init(shape: Int, outline: Int) {
        self.shape = shape
        self.outline = outline
    }

    public static let start = MoldWeights(shape: 70, outline: 30)
}

/// How closely clay matches a target, in two parts from 0 to 1, as the spec counts them. They are kept with each result, so a score
/// can be given again with other weights.
public struct MoldScore: Codable, Equatable, Sendable {
    /// The clay inside the target less the clay outside it, as a share of the target's volume; never below 0.
    public let shape: Double
    /// The silhouettes' overlap as a share of both together, from the front, the side and the top, averaged.
    public let outline: Double

    public init(shape: Double, outline: Double) {
        self.shape = shape
        self.outline = outline
    }

    /// 0 to 100, shown as the accuracy in percent.
    public func points(_ weights: MoldWeights = .start) -> Int {
        // Saved results can be edited: any number has to come out between 0 and 100 without trapping.
        let total = Double(weights.shape) * shape + Double(weights.outline) * outline
        guard total.isFinite else { return 0 }
        return Int(min(100, max(0, total)).rounded())
    }

    public init(clay: MoldGrid, target: MoldGrid) {
        let n = MoldGrid.size
        var inside = 0, outside = 0, targetVolume = 0
        // Silhouettes: from the front (looking along z), the side (along x) and the top (along y).
        var front = [UInt8](repeating: 0, count: n * n), side = front, top = front
        for z in 0..<n {
            for y in 0..<n {
                for x in 0..<n {
                    let index = MoldGrid.index(x, y, z)
                    let isClay = clay.cells[index] >= MoldGrid.solid, isTarget = target.cells[index] >= MoldGrid.solid
                    if isTarget { targetVolume += 1 }
                    if isClay { if isTarget { inside += 1 } else { outside += 1 } }
                    let bits: UInt8 = (isClay ? 1 : 0) | (isTarget ? 2 : 0)
                    front[x + n * y] |= bits
                    side[z + n * y] |= bits
                    top[x + n * z] |= bits
                }
            }
        }
        shape = targetVolume == 0 ? 0 : Double(max(0, inside - outside)) / Double(targetVolume)
        func overlap(_ view: [UInt8]) -> Double {
            var both = 0, either = 0
            for bits in view where bits != 0 {
                either += 1
                if bits == 3 { both += 1 }
            }
            return either == 0 ? 0 : Double(both) / Double(either)
        }
        outline = (overlap(front) + overlap(side) + overlap(top)) / 3
    }
}
