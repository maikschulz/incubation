import simd

/// The glide of the battle camera to a unit (`0x40eee0`, called by `0x40edb0` and the user view's setter `0x4529d0`): the camera does not jump to the soldier it follows, it approaches him a step a draw (20 a second).
/// Each draw takes a third of what is left of every coordinate if any of them was 500 or more away when the glide began, a sixth if all were nearer; it ends, snapping to the goal, once every coordinate is within 30.
/// A move of more than 32,000 along x is not shown at all: the camera is put there at once.
public struct CameraGlide: Sendable, Equatable {
    public static let jumpDistance: Float = 32000, farDistance: Float = 500, arrivalDistance: Float = 30

    public let goal: SIMD3<Float>
    /// A third of what is left each draw (some coordinate began 500 or more away) or a sixth.
    public let divisor: Float

    /// A glide from `start` to `goal`, or nil if the move is too long to be shown (`jumpDistance`).
    public init?(from start: SIMD3<Float>, to goal: SIMD3<Float>) {
        guard abs(start.x - goal.x) <= Self.jumpDistance else { return nil }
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
