import simd

/// The glide of the battle camera (`0x40eee0(eye x, y, height, target x, y, height)`, called by `0x40edb0`, the user view's setter `0x4529d0` and the script's camera commands): the camera does not jump to where it is sent, it approaches it a draw
/// at a time (20 a second). **Read with the routine run in an emulator** (`tools/reverse/glide_emulator.py`, `glideCases.json`: 200 random starts and goals, the cameras it hands to `SetCamera`, draw by draw):
///
/// * one loop over **all six** coordinates, the eye and the point looked at, with **one divisor** fixed at the start: a third if any of the six differences was 500 or more, a sixth if all were nearer;
/// * each draw sets the camera **where it stands** (the first draw changes nothing), waits, then moves every coordinate by the difference to its goal divided by the divisor (truncated towards zero);
/// * the loop ends when **the step it has just taken** is within 30 on all six coordinates (the first time, when nothing has been taken yet, the differences themselves): the camera is **not put on the goal**, it stays where the last
///   `SetCamera` left it, up to 90 units (a third) or 185 (a sixth) short of it;
/// * when the eye's height (the third coordinate) is more than 32,000 from its goal the camera is put on the goals at once (`0x40ef27`), without a glide. The eye's height stays within 800...19,200 in the battle, so a turn of the view always glides.
public struct ViewGlide: Sendable, Equatable {
    public static let jumpDistance: Float = 32000, farDistance: Float = 500, arrivalDistance: Float = 30

    /// The camera as the last draw set it.
    public private(set) var eye: SIMD3<Float>, aim: SIMD3<Float>
    public let eyeGoal: SIMD3<Float>, aimGoal: SIMD3<Float>
    public let divisor: Float
    /// Where the next draw will move the camera from (one step ahead of `eye` and `aim` once the glide has begun).
    private var nextEye: SIMD3<Float>, nextAim: SIMD3<Float>
    /// What the loop compares with 30: the differences to the goals at first, then the step just taken.
    private var testEye: SIMD3<Float>, testAim: SIMD3<Float>

    /// nil when the move is too long to be shown: the caller puts the camera on the goals.
    public init?(eye: SIMD3<Float>, aim: SIMD3<Float>, eyeGoal: SIMD3<Float>, aimGoal: SIMD3<Float>) {
        guard abs(eye.y - eyeGoal.y) <= Self.jumpDistance else { return nil }
        self.eye = eye; self.aim = aim; self.nextEye = eye; self.nextAim = aim
        self.eyeGoal = eyeGoal; self.aimGoal = aimGoal
        testEye = eye - eyeGoal; testAim = aim - aimGoal
        let far = [testEye, testAim].contains { abs($0.x) >= Self.farDistance || abs($0.y) >= Self.farDistance || abs($0.z) >= Self.farDistance }
        divisor = far ? 3 : 6
    }

    private static func within(_ v: SIMD3<Float>) -> Bool { abs(v.x) <= arrivalDistance && abs(v.y) <= arrivalDistance && abs(v.z) <= arrivalDistance }

    /// One draw: the camera is set where it stands, then moved on. Returns false when the loop ends (the camera stays as the last draw set it).
    public mutating func step() -> Bool {
        if Self.within(testEye) && Self.within(testAim) { return false }
        func part(_ v: SIMD3<Float>) -> SIMD3<Float> { SIMD3((v.x / divisor).rounded(.towardZero), (v.y / divisor).rounded(.towardZero), (v.z / divisor).rounded(.towardZero)) }
        let stepEye = part(nextEye - eyeGoal), stepAim = part(nextAim - aimGoal)
        eye = nextEye; aim = nextAim
        nextEye -= stepEye; nextAim -= stepAim
        testEye = stepEye; testAim = stepAim
        return true
    }

    /// The draws the glide takes (how long the picture is moving).
    public var draws: Int {
        var copy = self, n = 0
        while copy.step(), n < 400 { n += 1 }
        return n
    }
}
