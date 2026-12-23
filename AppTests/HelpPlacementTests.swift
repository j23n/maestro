import CoreGraphics
import Testing
@testable import Maestro

@Suite struct HelpPlacementTests {
    let page = CGSize(width: 800, height: 600)

    private func word(x: CGFloat = 400, y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 60, height: 24) }

    @Test func goesBelowTheWordWhenItFits() {
        let frame = HelpPlacement.frame(beside: word(y: 100), on: page, height: 300)
        #expect(frame == CGRect(x: 240, y: 132, width: 380, height: 300))
    }

    @Test func goesAboveAWordNearTheBottom() {
        let frame = HelpPlacement.frame(beside: word(y: 500), on: page, height: 300)
        #expect(frame.maxY == 492)
        #expect(frame.height == 300)
    }

    @Test(arguments: [200, 290, 400] as [CGFloat])
    func shrinksOnTheSideWithMoreRoom(y: CGFloat) {
        let word = word(y: y)
        let frame = HelpPlacement.frame(beside: word, on: page, height: 900)
        #expect(!frame.intersects(word))
        #expect(frame.minY >= HelpPlacement.margin && frame.maxY <= page.height - HelpPlacement.margin)
        #expect((frame.minY > word.maxY) == (y < 288))
    }

    @Test(arguments: [0, 740] as [CGFloat])
    func staysOnThePageBesideAWordAtItsEdge(x: CGFloat) {
        let frame = HelpPlacement.frame(beside: word(x: x, y: 100), on: page, height: 300)
        #expect(frame.minX >= HelpPlacement.margin && frame.maxX <= page.width - HelpPlacement.margin)
    }

    @Test(arguments: [-400, 1000] as [CGFloat])
    func staysOnThePageWhenItsWordIsScrolledOff(y: CGFloat) {
        let frame = HelpPlacement.frame(beside: word(y: y), on: page, height: 300)
        #expect(frame.minY >= 0 && frame.maxY <= page.height)
        #expect(frame.height == 300)
    }

    @Test func fitsANarrowPage() {
        let frame = HelpPlacement.frame(beside: word(x: 100, y: 100), on: CGSize(width: 320, height: 600), height: 200)
        #expect(frame.minX == 12 && frame.width == 296)
    }
}
