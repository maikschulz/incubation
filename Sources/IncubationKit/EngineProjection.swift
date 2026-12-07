import Foundation

/// The engine's own camera matrix and projection, in its fixed point (`Eng3d.dll`: `_E3D_make_horizontal_direction_matrix` `0x4021dc` -> `0x412124`, and `_E3D_c_rotate_and_project_coord`, ordinal 16, `0x4020fc` -> `0x4112a9`), which the executable's
/// `SetCamera` (`0x403560`) and `0x403960` call. **Checked against the DLL**: `tools/reverse/projection_emulator.py` runs both on random cameras and points and `Tests/IncubationKitTests/projectionCases.json` holds the answers.
///
/// The engine's axes are the map's: x, depth (the cell's y) and **height last** (the project's world is x, height, depth). A matrix is nine words (14 bits of fraction): the camera's forward vector in the second column, its
/// horizontal side in the first and the up vector in the third, all made from the direction eye -> target (the camera never rolls).
public enum EngineProjection {
    /// The battle's surface is 520 x 340 pixels (`0x40b4d0`), the focal length the width x 10 / 13 (`0x403460`) and the centre half the surface (`0x404850`).
    public static let battleFocal: Int32 = 400
    public static let battleCentre = (x: Int32(260), y: Int32(170))

    /// `0x41217d` (and the shared square root `0x41221c`): the vector scaled to a length of 2^14, each word `(v << 14) / length`.
    static func normalised(_ x: Int32, _ y: Int32, _ z: Int32) -> (Int32, Int32, Int32) {
        var sum = Int64(x) * Int64(x) + Int64(y) * Int64(y) + Int64(z) * Int64(z)   // edx:eax, 64 bits (the sums of three squares of 32-bit words cannot overflow it)
        var shift: UInt32 = 0
        while sum >> 32 != 0 || UInt32(truncatingIfNeeded: sum) >= 0x3fff_ffff {
            sum = Int64(bitPattern: UInt64(bitPattern: sum) >> 2)
            shift += 1
        }
        // `0x41221c`: the bitwise square root of eax.
        var rest = Int32(truncatingIfNeeded: sum), root: Int32 = 0, bit: Int32 = 0x1000_0000
        repeat {
            let probe = root &+ bit
            root >>= 1
            if rest >= probe { rest &-= probe; root &+= bit }
            bit >>= 2
        } while bit != 0
        var length = root << Int32(shift)
        if length == 0 { length = 1 }
        func scale(_ v: Int32) -> Int32 { Int32(truncatingIfNeeded: (Int64(v) << 14) / Int64(length)) }
        return (scale(x), scale(y), scale(z))
    }

    /// `0x412124`: the nine words (row by row in memory order: indices 0...8 are the dwords at +0 ... +0x20) of the camera looking along `(dx, dy, dz)`.
    public static func matrix(direction dx: Int32, _ dy: Int32, _ dz: Int32) -> [Int32] {
        var m = [Int32](repeating: 0, count: 9)
        let (nx, ny, nz) = normalised(dx, dy, dz)
        m[1] = nx; m[4] = ny; m[7] = nz
        let (sx, sy, _) = normalised(nx, ny, 0)
        m[0] = sy; m[3] = -sx; m[6] = 0
        func product(_ a: Int32, _ b: Int32) -> Int32 { Int32(truncatingIfNeeded: (Int64(a) * Int64(b)) >> 14) }
        m[2] = product(m[3], m[7])
        m[5] = product(0 &- m[0], m[7])
        m[8] = Int32(truncatingIfNeeded: (Int64(m[0]) * Int64(m[4]) + Int64(0 &- m[3]) * Int64(m[1])) >> 14)
        return m
    }

    /// `0x4112a9`: the screen place of `point` for a camera at `eye` with `matrix`, or nil when the point is not farther away than the focal length (`jle`). The screen's y grows downwards.
    public static func project(point: SIMD3<Int32>, eye: SIMD3<Int32>, matrix m: [Int32], focal: Int32 = battleFocal, centre: (x: Int32, y: Int32) = battleCentre) -> (x: Int32, y: Int32)? {
        let d = (point.x &- eye.x, point.y &- eye.y, point.z &- eye.z)
        func dot(_ a: Int, _ b: Int, _ c: Int) -> Int32 {
            Int32(truncatingIfNeeded: (Int64(m[a]) * Int64(d.0) + Int64(m[b]) * Int64(d.1) + Int64(m[c]) * Int64(d.2)) >> 14)
        }
        let up = dot(2, 5, 8), side = dot(0, 3, 6), depth = dot(1, 4, 7)
        guard depth > focal else { return nil }
        let x = Int32(truncatingIfNeeded: Int64(side) * Int64(focal) / Int64(depth)) &+ centre.x
        let y = centre.y &- Int32(truncatingIfNeeded: Int64(up) * Int64(focal) / Int64(depth))
        return (x, y)
    }

    /// The project's world (x, height, depth) as the engine's integer axes (x, depth, height).
    public static func engine(_ world: SIMD3<Float>) -> SIMD3<Int32> { SIMD3(Int32(world.x), Int32(world.z), Int32(world.y)) }

    /// `0x403960` for the executable's camera (`eye` looking at `target`, both in world units): where `point` lands on the 520 x 340 surface, nil when it is not in front of the lens.
    public static func screenPoint(of point: SIMD3<Float>, eye: SIMD3<Float>, target: SIMD3<Float>) -> (x: Int32, y: Int32)? {
        let (e, t) = (engine(eye), engine(target))
        let m = matrix(direction: t.x &- e.x, t.y &- e.y, t.z &- e.z)
        return project(point: engine(point), eye: e, matrix: m)
    }
}
