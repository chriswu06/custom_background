import Foundation
import simd

/// The surface of clay or a target, smooth over the grid, to be drawn: one point in each cell the surface crosses, and two triangles
/// across each edge of the grid it crosses ("surface nets"). Triangles turn counterclockwise seen from outside.
public struct MoldMesh: Sendable {
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    public var indices: [UInt32] = []

    public var isEmpty: Bool { indices.isEmpty }

    public init(_ grid: MoldGrid) {
        let n = MoldGrid.size, m = n - 1
        let threshold = Float(MoldGrid.solid)
        let cells = grid.cells
        func value(_ x: Int, _ y: Int, _ z: Int) -> Float { Float(cells[MoldGrid.index(x, y, z)]) }
        var point = [Int32](repeating: -1, count: m * m * m)
        func cube(_ x: Int, _ y: Int, _ z: Int) -> Int { x + m * (y + m * z) }

        // A point in each cell the surface crosses, where its edges cross it on average.
        for z in 0..<m {
            for y in 0..<m {
                for x in 0..<m {
                    var corner = SIMD8<Float>()
                    var mask = 0
                    for k in 0..<8 {
                        corner[k] = value(x + (k & 1), y + ((k >> 1) & 1), z + ((k >> 2) & 1))
                        if corner[k] >= threshold { mask |= 1 << k }
                    }
                    guard mask != 0, mask != 255 else { continue }
                    var sum = SIMD3<Float>(repeating: 0), count: Float = 0
                    for k in 0..<8 {
                        for axis in 0..<3 where k & (1 << axis) == 0 {
                            let other = k | (1 << axis)
                            guard (mask >> k) & 1 != (mask >> other) & 1 else { continue }
                            let t = (threshold - corner[k]) / (corner[other] - corner[k])
                            let a = Self.offset(k), b = Self.offset(other)
                            sum += a + (b - a) * t
                            count += 1
                        }
                    }
                    // Clay is denser inside, so outward is against the rise.
                    let rise = SIMD3<Float>(
                        corner[1] + corner[3] + corner[5] + corner[7] - corner[0] - corner[2] - corner[4] - corner[6],
                        corner[2] + corner[3] + corner[6] + corner[7] - corner[0] - corner[1] - corner[4] - corner[5],
                        corner[4] + corner[5] + corner[6] + corner[7] - corner[0] - corner[1] - corner[2] - corner[3])
                    point[cube(x, y, z)] = Int32(positions.count)
                    positions.append(SIMD3<Float>(Float(x), Float(y), Float(z)) + sum / count)
                    let length = simd_length(rise)
                    normals.append(length > 0 ? -rise / length : SIMD3<Float>(0, 1, 0))
                }
            }
        }

        // Two triangles across each grid edge the surface crosses, between the four cells around it.
        func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, flip: Bool) {
            let p = [point[a], point[b], point[c], point[d]]
            guard p.allSatisfy({ $0 >= 0 }) else { return }
            let q = p.map { UInt32($0) }
            if flip { indices += [q[0], q[2], q[1], q[0], q[3], q[2]] } else { indices += [q[0], q[1], q[2], q[0], q[2], q[3]] }
        }
        for z in 0..<n {
            for y in 0..<n {
                for x in 0..<n {
                    let here = value(x, y, z) >= threshold
                    // Along x: the cells around the edge lie in y and z.
                    if x < m, y > 0, z > 0, y < m, z < m, here != (value(x + 1, y, z) >= threshold) {
                        quad(cube(x, y - 1, z - 1), cube(x, y, z - 1), cube(x, y, z), cube(x, y - 1, z), flip: !here)
                    }
                    // Along y: in z and x.
                    if y < m, x > 0, z > 0, x < m, z < m, here != (value(x, y + 1, z) >= threshold) {
                        quad(cube(x - 1, y, z - 1), cube(x - 1, y, z), cube(x, y, z), cube(x, y, z - 1), flip: !here)
                    }
                    // Along z: in x and y.
                    if z < m, x > 0, y > 0, x < m, y < m, here != (value(x, y, z + 1) >= threshold) {
                        quad(cube(x - 1, y - 1, z), cube(x, y - 1, z), cube(x, y, z), cube(x - 1, y, z), flip: !here)
                    }
                }
            }
        }
    }

    private static func offset(_ k: Int) -> SIMD3<Float> {
        SIMD3<Float>(Float(k & 1), Float((k >> 1) & 1), Float((k >> 2) & 1))
    }

    /// The volume the triangles close in, positive when they turn the right way: for checking the mesh.
    public var enclosedVolume: Float {
        var total: Float = 0
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = positions[Int(indices[i])], b = positions[Int(indices[i + 1])], c = positions[Int(indices[i + 2])]
            total += simd_dot(a, simd_cross(b, c))
        }
        return total / 6
    }
}
