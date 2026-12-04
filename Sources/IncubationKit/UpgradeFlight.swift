import Foundation

/// The camera flight that opens an upgrade place (`PlayLocationAnimation_Upgrade` `0x417510`, its loop `0x417000`), ported from the executable and checked frame by frame against the executable itself run in
/// an x86 emulator (`tools/reverse/flight_emulator.py`).
///
/// The map script's `CreateCameraPath` gives one point of kind 0 (what the camera looks at) and several of kind 1 (the route). The eye starts on the first route point and flies toward each following one in turn, as a
/// smoothed velocity: every frame the wanted velocity is the direction to the waypoint (the larger of its x and y parts is 1, the climb is the height difference over the flat distance) times a speed (800;
/// toward the *last* waypoint 800 x the Manhattan distance left over the distance at the start of that leg, and the flight ends when that falls under 80), and the velocity moves by a 1/n of the way to it, n
/// starting at 40 and falling to 5. A leg ends when the eye is within 3,200 (one cell) of the waypoint on every axis. The flight takes 85 to 242 frames (4 to 12 s at the frame function's 20 a second) when a place opens; the picture behind the upgrade menus is the **last frame**, a still.
/// The result is in the stored units, 16 times the script's (3,200 to a cell, x and y on the ground, z up).
public enum UpgradeFlight {
    public struct Frame: Sendable, Equatable {
        public let eye: SIMD3<Int>
        public let target: SIMD3<Int>
    }

    /// Every `SetCamera` the routine makes, in order; empty when the script has no kind-0 point or no route.
    public static func frames(path: [CameraPathPoint]) -> [Frame] {
        // `CreateCameraPath` (`0x416f14`) stores every coordinate shifted left by 4, and the flight works in those units (they are the renderer's world units).
        func point(_ p: CameraPathPoint) -> SIMD3<Int> { SIMD3(Int(p.x), Int(p.y), Int(p.z)) &* 16 }
        guard let aim = path.first(where: { $0.kind == 0 }) else { return [] }
        let route = path.filter { $0.kind == 1 }.map(point)
        guard let first = route.first else { return [] }
        let target = point(aim)
        var eye = first, index = 1
        var velocity = SIMD3<Int>(0, 0, 0)
        var firstStep = true
        var done = false
        var frames: [Frame] = []
        while true {
            guard index < route.count else { frames.append(Frame(eye: eye, target: target)); break }
            let waypoint = route[index]
            let last = index + 1 == route.count
            index += 1
            let start = eye
            var smoothing = 40, speed = 800
            while true {
                let apart = eye &- waypoint
                if abs(apart.x) <= 3200, abs(apart.y) <= 3200, abs(apart.z) <= 3200 { break }
                if done { return frames }
                if last {
                    let before = abs(start.x - waypoint.x) + abs(start.z - waypoint.z) + abs(start.y - waypoint.y)
                    let now = abs(apart.x) + abs(apart.z) + abs(apart.y)
                    if before != 0 { speed = now * 800 / before }
                    if speed < 80 { done = true }
                }
                let direction = Self.direction(from: eye, to: waypoint)
                let wanted = SIMD3(Int(direction.x * Double(speed)), Int(direction.y * Double(speed)), Int(direction.z * Double(speed)))
                if firstStep { velocity = SIMD3(wanted.x / smoothing, wanted.y / smoothing, wanted.z / smoothing); firstStep = false }
                else { velocity = velocity &+ SIMD3((wanted.x - velocity.x) / smoothing, (wanted.y - velocity.y) / smoothing, (wanted.z - velocity.z) / smoothing) }
                if smoothing > 5 { smoothing -= 1 }
                eye = eye &+ velocity
                frames.append(Frame(eye: eye, target: target))
            }
        }
        return frames
    }

    /// The still the menus show: the last frame.
    public static func finalFrame(path: [CameraPathPoint]) -> Frame? { frames(path: path).last }

    /// `0x46d400` in its shifted mode: the unit direction in x and y (the larger part 1) and the climb per flat distance, the coordinates taken in eighths.
    static func direction(from a: SIMD3<Int>, to b: SIMD3<Int>) -> SIMD3<Double> {
        var ratio = b.x == a.x ? 1.0 : abs(Double(b.y - a.y) / Double(b.x - a.x))
        if a.y < b.y {} else if a.y == b.y { ratio = 0 } else { ratio *= -1 }
        let sign: Double = a.x < b.x ? 1 : (a.x == b.x ? 0 : -1)
        let divisor = abs(ratio) <= abs(sign) ? abs(sign) : abs(ratio)
        var climb = 0.0
        if b.z != a.z {
            let (dx, dy) = ((a.x >> 3) - (b.x >> 3), (a.y >> 3) - (b.y >> 3))
            let flat = Int(Double(dx * dx + dy * dy).squareRoot())
            climb = Double((b.z >> 3) - (a.z >> 3)) / Double(flat)
        }
        return SIMD3(sign / divisor, ratio / divisor, climb)
    }
}
