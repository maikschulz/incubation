import Testing
@testable import IncubationKit

@Suite struct CanvasScaleTests {
    @Test func atFactorOneThePictureIsTheScreen() {
        let scale = CanvasScale(1)
        #expect(scale.width == 640 && scale.height == 480)
        let view = scale.rect(x: 60, y: 34, width: 520, height: 340)
        #expect([view.x, view.y, view.width, view.height] == [60, 34, 520, 340])
        #expect(scale.logical(639) == 639)
    }

    @Test(arguments: [1.0, 1.5, 2.0, 2.71875, 3.0, 4.6541666])
    func theBlocksTileThePictureAndLeadBack(factor: Double) {
        let scale = CanvasScale(factor)
        var next = 0
        for column in 0..<640 {
            #expect(scale.edge(column) == next)
            next = scale.edge(column + 1)
            #expect(next > scale.edge(column))
            #expect(scale.logical(scale.edge(column)) == column && scale.logical(next - 1) == column)
        }
        #expect(next == scale.width)
    }

    @Test func theScaleFitsTheSpaceAndNeverShrinksTheScreen() {
        #expect(CanvasScale.fitting(width: 1920, height: 1440).factor == 3)
        #expect(CanvasScale.fitting(width: 3456, height: 2160).factor == 4.5, "the height limits a wide screen")
        #expect(CanvasScale.fitting(width: 320, height: 240).factor == 1)
        #expect(CanvasScale.fitting(width: 0, height: 0).factor == 1)
    }
}
