/// One two-finger gesture on a trackpad, told apart into scrolling up and down and swiping sideways, neither of which the executable has. The first movement decides which it is for the
/// whole gesture, the momentum after the fingers have left included, so a scroll that drifts sideways does not swipe and a swipe does not scroll.
public struct TrackpadGesture: Sendable {
    public enum Move: Equatable, Sendable {
        case none
        /// The event is part of a scroll up or down.
        case scroll
        /// The swipe is complete; each gesture gives one at the most.
        case swipe(left: Bool)
    }

    /// The movement that shows which way the gesture goes, and the one that makes a swipe, in points.
    static let decisive: Float = 6, swipe: Float = 40

    private enum Kind { case undecided, scroll, sideways, swiped }
    private var kind = Kind.undecided
    private var x: Float = 0, y: Float = 0

    public init() {}

    /// The next event's movement; `x` is positive as the fingers go right, whatever the scrolling direction is set to.
    public mutating func move(x dx: Float, y dy: Float) -> Move {
        x += dx; y += dy
        if kind == .undecided, max(abs(x), abs(y)) >= Self.decisive { kind = abs(x) > abs(y) ? .sideways : .scroll }
        switch kind {
        case .scroll: return dy == 0 ? .none : .scroll
        case .sideways where abs(x) >= Self.swipe:
            kind = .swiped
            return .swipe(left: x < 0)
        default: return .none
        }
    }
}
