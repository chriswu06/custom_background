import Foundation

public enum MoldDifficulty: Int, Codable, CaseIterable, Comparable, Sendable {
    case easy, medium, hard

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .easy: "Easy"
        case .medium: "Medium"
        case .hard: "Hard"
        }
    }
}

/// A shape to sculpt. These are made in code from a few numbers each; the bedroom's harder things (the cat, the rubber duck, the
/// teapot and Clay himself) come as models from Blender, and join the list when they are made.
public enum MoldShapeID: String, Codable, CaseIterable, Comparable, Sendable {
    case ball, cube, donut, mug, heart
    case apple, mushroom, snowman, star, bell

    public static func < (a: Self, b: Self) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }

    public var title: String {
        switch self {
        case .ball: "Ball"
        case .cube: "Cube"
        case .donut: "Donut"
        case .mug: "Mug"
        case .heart: "Heart"
        case .apple: "Apple"
        case .mushroom: "Mushroom"
        case .snowman: "Snowman"
        case .star: "Star"
        case .bell: "Bell"
        }
    }

    public var difficulty: MoldDifficulty {
        switch self {
        case .ball, .cube, .donut, .mug, .heart: .easy
        case .apple, .mushroom, .snowman, .star, .bell: .medium
        }
    }

    /// Where it is in Clay's bedroom, for when the room is drawn.
    public var placeInRoom: String {
        switch self {
        case .ball: "under the bed"
        case .cube: "a block on the shelf"
        case .donut: "on a plate on the desk"
        case .mug: "on the desk"
        case .heart: "a cushion on the bed"
        case .apple: "in the bowl on the desk"
        case .mushroom: "a lamp by the bed"
        case .snowman: "on the windowsill"
        case .star: "on the windowsill"
        case .bell: "on the windowsill"
        }
    }

    /// The cells the shape fills, standing on the turntable in its middle. Made once for each shape, as it never changes.
    public var target: MoldGrid {
        Self.targets.lock.lock()
        defer { Self.targets.lock.unlock() }
        if let target = Self.targets.made[self] { return target }
        let target = MoldGrid(shape: contains)
        Self.targets.made[self] = target
        return target
    }

    private final class Targets: @unchecked Sendable {
        let lock = NSLock()
        var made: [MoldShapeID: MoldGrid] = [:]
    }

    private static let targets = Targets()

    /// Whether a point, in cells as `MoldGrid` counts them, is inside the shape. Only + − × ÷ and square roots, which every system
    /// computes alike, so the cells come out the same everywhere.
    func contains(_ x: Double, _ y: Double, _ z: Double) -> Bool {
        // From the middle of the turntable's top.
        let X = x - MoldGrid.middle, Y = y - (Double(MoldGrid.floor) - 0.5), Z = z - MoldGrid.middle
        func sq(_ v: Double) -> Double { v * v }
        switch self {
        case .ball:
            return sq(X) + sq(Y - 11) + sq(Z) <= sq(11)
        case .cube:
            return abs(X) <= 9 && Y >= 0 && Y <= 18 && abs(Z) <= 9
        case .donut:
            let ring = (sq(X) + sq(Z)).squareRoot() - 10
            return sq(ring) + sq(Y - 4.6) <= sq(4.6)
        case .mug:
            let across = sq(X) + sq(Z)
            let cup = across <= sq(8) && Y >= 0 && Y <= 17 && !(across < sq(6) && Y >= 2)
            let loop = (sq(X - 8) + sq(Y - 8.5)).squareRoot() - 4.5
            let handle = X >= 7 && sq(loop) + sq(Z) <= sq(1.7)
            return cup || handle
        case .heart:
            // (u² + v² − 1)³ − u²v³ ≤ 0, its point cut flat to stand on.
            let u = X / 8.9, v = Y / 8.9 - 0.8
            let a = sq(u) + sq(v) - 1
            return a * a * a - sq(u) * v * v * v <= 0 && abs(Z) <= 4.5 && Y >= 0
        case .apple:
            let body = sq(X) + sq((Y - 9.5) / 0.9) + sq(Z) <= sq(10)
            let dimple = sq(X) + sq(Y - 19.2) + sq(Z) <= sq(3)
            let stem = sq(X) + sq(Z) <= sq(1.2) && Y >= 15 && Y <= 22
            return (body && !dimple) || stem
        case .mushroom:
            let stem = sq(X) + sq(Z) <= sq(4.5) && Y >= 0 && Y <= 11
            let cap = Y >= 10 && (sq(X) + sq(Z)) / 144 + sq(Y - 10) / 64 <= 1
            return stem || cap
        case .snowman:
            return sq(X) + sq(Y - 8) + sq(Z) <= sq(8)
                || sq(X) + sq(Y - 20) + sq(Z) <= sq(6)
                || sq(X) + sq(Y - 28.7) + sq(Z) <= sq(4.2)
        case .star:
            let u = X / 12, v = (Y - 8.6) / 12
            guard Self.inStar(u, v) else { return false }
            // Thinner toward the points.
            let fromMiddle = (sq(u) + sq(v)).squareRoot()
            return abs(Z) <= 3.6 - 1.8 * min(1, fromMiddle)
        case .bell:
            let across = (sq(X) + sq(Z)).squareRoot()
            if Y >= 0 && Y <= 16 {
                let t = 1 - Y / 16
                return across <= 5 + 6 * t * t + (Y < 1.5 ? 0.6 : 0)
            }
            return (Y > 16 && sq(across) + sq(Y - 16) <= sq(5)) || sq(across) + sq(Y - 22.5) <= sq(2)
        }
    }

    /// A five-pointed star with one point up, its points 1 from the middle and the corners between them 0.42.
    private static let starCorners: [(Double, Double)] = {
        // cos and sin of 18°, 54° and 90°, written out so that no system's sine is asked.
        let c18 = 0.951_056_516_295_153_5, s18 = 0.309_016_994_374_947_45
        let c54 = 0.587_785_252_292_473_2, s54 = 0.809_016_994_374_947_5
        let r = 0.42
        let outer = [(0.0, 1.0), (-c18, s18), (-c54, -s54), (c54, -s54), (c18, s18)]
        let inner = [(-c54 * r, s54 * r), (-c18 * r, -s18 * r), (0.0, -r), (c18 * r, -s18 * r), (c54 * r, s54 * r)]
        return (0..<5).flatMap { [outer[$0], inner[$0]] }
    }()

    private static func inStar(_ x: Double, _ y: Double) -> Bool {
        var inside = false
        var j = starCorners.count - 1
        for i in starCorners.indices {
            let (xi, yi) = starCorners[i], (xj, yj) = starCorners[j]
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
            j = i
        }
        return inside
    }
}

/// The shapes there are, by difficulty.
public enum MoldLibrary {
    public static let shapes: [MoldShapeID] = MoldShapeID.allCases

    public static func shapes(_ difficulty: MoldDifficulty) -> [MoldShapeID] { shapes.filter { $0.difficulty == difficulty } }
}
