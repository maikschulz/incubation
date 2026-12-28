import Foundation
import simd

/// Where the user view (camera mode 2, `0x4529d0` called with 8 and 7 by `0x4510a0`) puts its eye for a soldier, as the executable computes it, wall avoidance included.
///
/// 1. The eye stands `(8 + 6) x 1600` along x and `8 x 1600` along the depth from the point looked at, on the corner the view direction names, and `(7 + 3) x 1600` above it (`0x452c33`...).
/// 2. It is clamped to the map: x and depth to 800...(size - 1) x 3200, the height to 800...the level's camera height (`0x453420`; 19,200 to 64,000 in the shipped maps, from the level file: `LevelMap.cameraHeight`).
/// 3. If the clamp left it nearer than 9,600 to the soldier along x, or along the depth, the height changes by `|dx| - 12,800` (`0x452db9`...`0x452de7`): squeezed against the border, the camera comes down.
/// 4. **The wall test** (`0x453510`): two rays are cast from the eye, one to the point 1,600 above the soldier's cell floor and one to 2,400 above that (`0x403e90`, the scene walk `0x453490`). While either meets the scene the eye
///    is turned about the soldier by 51 angle words (4.5 degrees), alternately to one side and the other with a growing swing (the cumulative offsets are +1, -1, +2, -2, ... steps), clamped again each time, for at most 70 turns.
///    The turn that ends it is the one after which both rays are free; after 70 turns without success the eye is left as it was before the test.
public enum UserView {
    /// The two numbers of the formula (`0x452c33`: the eye stands `(level + 6) x 1600` along x, `level x 1600` along the depth and `(heightLevel + 3) x 1600` above the point looked at). The call the executable makes (`0x4510a0`,
    /// `0x453d1a`) passes **8 and 7**, which puts the eye 30,600 away. An earlier fit of the first two screenshots (36 pixels a cell) had suggested 10 and 10; a screenshot of an ordinary move order (`_C_100`, the view from the
    /// third corner) puts the cost markers of the cells round the soldier within a few pixels of this project's at 8 and 7, so the executable's numbers are right and used.
    public static let level: Float = 8
    public static let heightLevel: Float = 7
    /// The mouse wheel and the trackpad, which the executable does not have, move the eye's height as a drag with both buttons does (`0x452710`); this is that drag's vertical movement in pixels for a
    /// scroll of `amount`, positive upward scrolls taking the eye up. A wheel's event is a step of 20 pixels whatever its size; a trackpad (`precise`) reports canvas pixels, and the eye follows the fingers pixel for pixel.
    public static func heightDrag(scroll amount: Float, precise: Bool) -> Float {
        if precise { return -amount }
        return amount == 0 ? 0 : amount > 0 ? -20 : 20
    }

    /// The limits of `0x453320`: the lowest the eye may be on any axis, and the highest (`[0x4fd0f4]`, read from the level file: `GameState.cameraHeight`; 19,200 is what the struct holds before a file is read).
    public static let lowest: Float = 800
    public static let highest: Float = 19200
    /// The ray's targets (`0x452e0e`, `0x4535d8`): 1,600 above the floor of the soldier's cell, and 2,400 higher for the second.
    public static let rayHeight: Float = 1600
    public static let secondRayRise: Float = 2400
    public static let turnWords: Float = 51
    public static let attempts = 70

    /// The eye's offset from the point looked at for a view direction (0 (+, +), 1 (+, -), 2 (-, -), 3 (-, +)), in this project's axes (x, height, depth).
    public static func offset(direction: Int, level: Float = UserView.level, heightLevel: Float = UserView.heightLevel) -> SIMD3<Float> {
        SIMD3((level + 6) * 1600 * (direction <= 1 ? 1 : -1), (heightLevel + 3) * 1600, level * 1600 * (direction == 0 || direction == 3 ? 1 : -1))
    }

    /// The first camera of a battle (`0x452420`), from which the free view rises (`freeView`: `0x450f60` -> `0x453150` finds the selected place still empty, -1, -1 from `0x4712a0`, and reads this camera back).
    /// `0x452420` takes the first cell in cell order whose byte is 70...73 (the placement field, `0x4310f0`) and puts the eye on the cell's object, looking straight down. This is what a map without such a cell
    /// gets instead: the middle of the eye's limits on both axes, `(lowest + (size - 1) x 3,200) / 2`, as high as `(lowest + highest) / 2`, aim 100 further along the depth and 100 above the floor.
    public static func deploymentCamera(width: Int, height: Int, highest: Float = UserView.highest) -> (eye: SIMD3<Float>, aim: SIMD3<Float>) {
        let size = Battlefield.cellSize
        let x = (lowest + Float(width - 1) * size) / 2, z = (lowest + Float(height - 1) * size) / 2
        return (SIMD3(x, (lowest + highest) / 2, z), SIMD3(x, 100, z + 100))
    }

    /// The camera the battle start-up sets before anything else (`0x41a71b`): on the floor of the cell (1, 1), looking straight up. Every player turn starts with the start-up, so the view of the turn's
    /// first soldier glides in from here.
    public static let startUpCamera = (eye: SIMD3<Float>(3200, 0, 3200), aim: SIMD3<Float>(3200, 3200, 3200))

    /// The free view's eye height and how far ahead of the eye it looks (`0x453270`).
    public static let freeHeight: Float = 24000
    public static let freeLead: Float = 3200

    /// The free view over a point of the map (`0x453150`: the point is clamped as the eye is, `0x453420`, then `0x453270` sets the height, whatever the level's limit, and aims at the floor ahead).
    public static func freeView(over point: SIMD2<Float>, width: Int, height: Int) -> (eye: SIMD3<Float>, aim: SIMD3<Float>) {
        let stand = clamp(SIMD3(point.x, lowest, point.y), width: width, height: height)
        return (SIMD3(stand.x, freeHeight, stand.z), SIMD3(stand.x, 0, stand.z + freeLead))
    }

    /// The executable's clamp of the eye (`0x453420`).
    public static func clamp(_ eye: SIMD3<Float>, width: Int, height: Int, highest: Float = UserView.highest) -> SIMD3<Float> {
        let size = Battlefield.cellSize
        return SIMD3(min(max(eye.x, lowest), max(lowest, Float(width - 1) * size)), min(max(eye.y, lowest), highest), min(max(eye.z, lowest), max(lowest, Float(height - 1) * size)))
    }

    /// The eye for a soldier whose point looked at is `aim` (his base plus his body height), standing on a floor `floor` high, in a map of `width` x `height` cells.
    public static func eye(aim: SIMD3<Float>, floor: Float, direction: Int, width: Int, height: Int, highest: Float = UserView.highest, scene: RayScene, level: Float = UserView.level, heightLevel: Float = UserView.heightLevel) -> SIMD3<Float> {
        var eye = clamp(aim + offset(direction: direction, level: level, heightLevel: heightLevel), width: width, height: height, highest: highest)
        let dx = abs(eye.x - aim.x), dz = abs(eye.z - aim.z)
        if dx < 9600 || dz < 9600 { eye.y += dx - 12800 }

        return turnedClear(eye: eye, about: SIMD3(aim.x, floor + rayHeight, aim.z), width: width, height: height, highest: highest, scene: scene)
    }

    /// The wall test `0x453510 (&eye, target)` on its own (the user view calls it, and so does a glow's first burst `0x4157b0`): the eye is turned about `target` until the rays to it and to 2,400 above it are free.
    public static func turnedClear(eye start: SIMD3<Float>, about target: SIMD3<Float>, width: Int, height: Int, highest: Float = UserView.highest, scene: RayScene) -> SIMD3<Float> {
        var eye = start
        let higher = target + SIMD3(0, secondRayRise, 0)
        var sign: Float = 1
        var turns = 0
        while !(scene.isClear(from: eye, to: target) && scene.isClear(from: eye, to: higher)) {
            turns += 1
            // A positive angle word turns clockwise seen from above, which is a smaller yaw of the orbit (`camera.yaw -= angle` of the two-button drag, `0x452500`).
            let angle = sign * Float(turns) * turnWords / 4096 * 2 * .pi
            let from = eye - target
            let radius = (from.x * from.x + from.z * from.z).squareRoot()
            let yaw = atan2(from.x, -from.z) - angle
            eye = clamp(target + SIMD3(radius * sin(yaw), from.y, -radius * cos(yaw)), width: width, height: height, highest: highest)
            sign = -sign
            // After the 70th turn the loop ends without testing the eye it made, and the routine **does not write the eye back** (`0x453699`: the stores are at `0x4536a1`, reached only when the rays are free): the
            // camera keeps the eye it came with.
            if turns >= attempts { return start }
        }
        return eye
    }

    /// The user view's pan (`0x452500`, mode 2, read; the direction routine `0x46d400` run in an emulator): the eye and the point looked at both move by `80 x (dx x fy - dy x fx, -dx x fx - dy x fy)` in (x, depth), where
    /// (fx, fy) is the direction from the eye to the point looked at **scaled so that its larger component is 1** (not to unit length: `0x46d400` returns (-1, -0.571) for the corner view's 22,400 / 12,800), and (dx, dy)
    /// the pointer's movement in pixels, dy down. A drag to the right moves them to the right of the view, a drag down towards the viewer.
    public static func panDelta(dx: Float, dy: Float, eye: SIMD3<Float>, aim: SIMD3<Float>) -> SIMD2<Float> {
        var f = SIMD2(aim.x - eye.x, aim.z - eye.z)
        let largest = max(abs(f.x), abs(f.y))
        guard largest > 0 else { return .zero }
        f /= largest
        return SIMD2(dx * f.y - dy * f.x, -dx * f.x - dy * f.y) * 80
    }

    /// The orbit (yaw, pitch, distance) that puts the camera at `eye` looking at `aim`.
    public static func orbit(eye: SIMD3<Float>, aim: SIMD3<Float>) -> (yaw: Float, pitch: Float, distance: Float) {
        let offset = eye - aim
        let ground = (offset.x * offset.x + offset.z * offset.z).squareRoot()
        return (atan2(offset.x, -offset.z), atan2(offset.y, ground), simd_length(offset))
    }
}
