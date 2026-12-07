import simd

/// The glide of the battle camera to a unit (`0x40eee0`, called by `0x40edb0` and the user view's setter `0x4529d0`): the camera does not jump to the soldier it follows, it approaches him a step a draw (20 a second).
/// Each draw takes a third of what is left of every coordinate if any of them was 500 or more away when the glide began, a sixth if all were nearer; it ends, snapping to the goal, once every coordinate is within 30.
/// A move of more than 32,000 in the third coordinate (the game's z, the height: this project's y) is not shown at all: the camera is put there at once (`0x40ef13`...`0x40ef27` compares the third output of the getter
/// `0x403780`, `[0x4fa438]`, with the third argument). An earlier reading took it for x, which made every turn of the view to the opposite corner (eye x 51,200 away) jump. The eye's height stays within 800...19,200, so a view turn always glides.
public struct CameraGlide: Sendable, Equatable {
    public static let jumpDistance: Float = 32000, farDistance: Float = 500, arrivalDistance: Float = 30

    public let goal: SIMD3<Float>
    /// A third of what is left each draw (some coordinate began 500 or more away) or a sixth.
    public let divisor: Float

    /// A glide from `start` to `goal`, or nil if the move is too long to be shown (`jumpDistance`).
    public init?(from start: SIMD3<Float>, to goal: SIMD3<Float>) {
        guard abs(start.y - goal.y) <= Self.jumpDistance else { return nil }
        self.goal = goal
        let difference = start - goal
        divisor = abs(difference.x) >= Self.farDistance || abs(difference.y) >= Self.farDistance || abs(difference.z) >= Self.farDistance ? 3 : 6
    }

    /// One draw: moves `position` towards the goal. Returns false once it has arrived (and is exactly on the goal).
    public func step(_ position: inout SIMD3<Float>) -> Bool {
        let difference = position - goal
        if abs(difference.x) <= Self.arrivalDistance, abs(difference.y) <= Self.arrivalDistance, abs(difference.z) <= Self.arrivalDistance {
            position = goal
            return false
        }
        // The executable's integer division truncates towards zero.
        position -= SIMD3((difference.x / divisor).rounded(.towardZero), (difference.y / divisor).rounded(.towardZero), (difference.z / divisor).rounded(.towardZero))
        return true
    }
}

/// The whole glide of `0x40eee0` as the executable runs it: **one** loop over the six coordinates of the eye and the point looked at, with one divisor for all (a third if any of the six differences was 500 or more when the glide began, a sixth
/// otherwise), ending, snapped onto the goals, when all six are within 30. If the eye's height (the third coordinate) is more than 32,000 from its goal the camera is put there at once (`0x40ef27`). `CameraGlide` is the same rule for one triple.
public struct ViewGlide: Sendable, Equatable {
    public private(set) var eye: SIMD3<Float>, aim: SIMD3<Float>
    public let eyeGoal: SIMD3<Float>, aimGoal: SIMD3<Float>
    public let divisor: Float

    /// nil when the move is too long to be shown: the caller puts the camera on the goals.
    public init?(eye: SIMD3<Float>, aim: SIMD3<Float>, eyeGoal: SIMD3<Float>, aimGoal: SIMD3<Float>) {
        guard abs(eye.y - eyeGoal.y) <= CameraGlide.jumpDistance else { return nil }
        self.eye = eye; self.aim = aim; self.eyeGoal = eyeGoal; self.aimGoal = aimGoal
        let far = [eye - eyeGoal, aim - aimGoal].contains { abs($0.x) >= CameraGlide.farDistance || abs($0.y) >= CameraGlide.farDistance || abs($0.z) >= CameraGlide.farDistance }
        divisor = far ? 3 : 6
    }

    /// One draw: returns false once all six coordinates are within 30 of their goals (and then sit exactly on them).
    public mutating func step() -> Bool {
        let (e, a) = (eye - eyeGoal, aim - aimGoal)
        if [e, a].allSatisfy({ abs($0.x) <= CameraGlide.arrivalDistance && abs($0.y) <= CameraGlide.arrivalDistance && abs($0.z) <= CameraGlide.arrivalDistance }) {
            eye = eyeGoal; aim = aimGoal
            return false
        }
        func part(_ v: SIMD3<Float>) -> SIMD3<Float> { SIMD3((v.x / divisor).rounded(.towardZero), (v.y / divisor).rounded(.towardZero), (v.z / divisor).rounded(.towardZero)) }
        eye -= part(e); aim -= part(a)
        return true
    }

    /// The draws the glide takes (how long the picture is moving).
    public var draws: Int {
        var copy = self, n = 0
        while copy.step(), n < 400 { n += 1 }
        return n
    }
}
