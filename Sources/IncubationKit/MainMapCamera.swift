import Foundation
import simd

/// The camera of the campaign's main map, from the executable.
///
/// The game keeps six globals (`0x510bb8`...`0x510bcc`) that `SetCamera` (`0x403560`) takes as the eye (x, y, height) and the target (x, y, height). The target is the middle of the
/// city, (56800, 56800) at height 0, and does not change. The eye comes from a table (`0x45d130`, called with the step of the campaign plus 50 whenever the map's step changes): the
/// camera moves higher and around the city as the campaign goes on. Steps without an entry (before 9, and 35 to 39) get the default eye, (-19072, 98096) at height 9088.
///
/// The 3D picture is drawn into a window of 518 x 306 pixels at (65, 57) (`0x4559e4`), with a focal length of the window's width times 10 / 13 (`0x403460`: the constant at `0x4b1010`).
public enum MainMapCamera {
    /// The window of the picture.
    public static let window = (x: 65, y: 57, width: 518, height: 306)
    /// The focal length in pixels (the engine's viewing distance).
    public static var focalLength: Float { Float(window.width) * 10 / 13 }
    /// The vertical field of view that focal length gives for the window, in radians.
    public static var verticalFieldOfView: Float { 2 * atan(Float(window.height) / 2 / focalLength) }

    /// What the camera looks at, as (x, height, z) in world units.
    public static let target = SIMD3<Float>(56800, 0, 56800)

    private static let standard = SIMD3<Float>(-19072, 9088, 98096)

    /// First step and last step of a stretch with the same eye, and the eye (x, height, z).
    private static let presets: [(steps: ClosedRange<Int>, eye: SIMD3<Float>)] = [
        (9...15, SIMD3(-19072, 19088, 98096)),
        (16...19, SIMD3(79968, 19088, 140032)),
        (20...20, SIMD3(15248, 18848, -18944)),
        (21...26, SIMD3(101984, 19184, -16800)),
        (27...30, SIMD3(-15072, 19200, 104672)),
        (31...33, SIMD3(14320, 18592, 132016)),
        (34...34, SIMD3(56912, 3984, 143168)),
        (40...46, SIMD3(73664, 19200, -27904)),
        (47...50, SIMD3(-21072, 19136, -21840)),
        (51...54, SIMD3(143104, 19200, 53360)),
        (55...65, SIMD3(121856, 19200, 0)),
        (66...69, SIMD3(74176, 19200, -27792)),
        (70...79, SIMD3(-3776, 14336, -4736)),
    ]

    /// The eye at a step of the campaign, as (x, height, z) in world units.
    public static func eye(step: Int) -> SIMD3<Float> {
        presets.first { $0.steps.contains(step) }?.eye ?? standard
    }
}

/// The window and lens of the battle's 3D picture, from the executable: the engine's surface is 520 x 340 pixels (`0x40b4d0`) shown at (60, 34), and its focal length is the width
/// times 10 / 13 (`0x403460`), exactly 400, which gives a vertical field of view of 2 atan(170 / 400).
public enum BattleView {
    public static let window = (x: 60, y: 34, width: 520, height: 340)
    public static var focalLength: Float { Float(window.width) * 10 / 13 }
    public static var verticalFieldOfView: Float { 2 * atan(Float(window.height) / 2 / focalLength) }
}
