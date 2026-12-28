/// How the game's 640 x 480 screen maps onto a picture `factor` times as large ("Full resolution"): each of the screen's pixels covers a block of the picture's, and neighbouring blocks meet without gaps or overlaps at any factor.
/// At factor 1 a block is one pixel and the picture is the screen itself.
public struct CanvasScale: Equatable, Sendable {
    public static let screen = (width: 640, height: 480)

    public let factor: Double

    public init(_ factor: Double = 1) { self.factor = factor.isFinite ? max(factor, 1) : 1 }

    /// The scale at which the screen, its shape kept, is as large as fits in a space of `width` x `height` pixels.
    public static func fitting(width: Double, height: Double) -> CanvasScale {
        CanvasScale(min(width / Double(screen.width), height / Double(screen.height)))
    }

    /// Where the screen's column or row `value` begins in the picture.
    public func edge(_ value: Int) -> Int { Int((Double(value) * factor).rounded()) }

    public var width: Int { edge(Self.screen.width) }
    public var height: Int { edge(Self.screen.height) }

    /// The block of the picture that a rectangle of the screen covers. It may reach past the picture when the rectangle does.
    public func rect(x: Int, y: Int, width: Int, height: Int) -> (x: Int, y: Int, width: Int, height: Int) {
        let (left, top) = (edge(x), edge(y))
        return (left, top, edge(x + width) - left, edge(y + height) - top)
    }

    /// The screen's column or row whose block holds the picture's pixel `pixel`.
    public func logical(_ pixel: Int) -> Int {
        var value = Int((Double(pixel) / factor).rounded(.down))
        while edge(value + 1) <= pixel { value += 1 }
        while edge(value) > pixel { value -= 1 }
        return value
    }
}
