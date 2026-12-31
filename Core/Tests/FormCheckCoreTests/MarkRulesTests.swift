import XCTest
@testable import FormCheckCore

/// Drawing on a clip. Invented marks only.
final class MarkRulesTests: XCTestCase {
    private func mark(_ kind: MarkKind, _ p: [Double], id: String = "m1") -> Mark { Mark(id: id, kind: kind, points: p) }
    private func near(_ a: [Double], _ b: [Double], line: UInt = #line) {
        XCTAssertEqual(a.count, b.count, line: line)
        for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: 1e-9, line: line) }
    }

    func testAngleIsMeasuredInThePicturesRealShape() {
        // Down-right by equal parts: 45° in a square picture, flatter in a wide one.
        let p = [MarkPoint(0.9, 0.5), MarkPoint(0.5, 0.5), MarkPoint(0.9, 0.9)]
        XCTAssertEqual(MarkRules.degrees(p, aspect: 1), 45)
        XCTAssertEqual(MarkRules.degrees(p, aspect: 16.0 / 9), 29)
        XCTAssertEqual(MarkRules.degrees([MarkPoint(0, 0.5), MarkPoint(0.5, 0.5), MarkPoint(1, 0.5)], aspect: 0.5), 180)
        XCTAssertNil(MarkRules.degrees([MarkPoint(0.5, 0.5), MarkPoint(0.5, 0.5), MarkPoint(1, 0.5)], aspect: 1))
        XCTAssertEqual(MarkRules.degreesText(152), "152°")
    }

    func testCircleRadiusInTheRealShape() {
        XCTAssertEqual(MarkRules.radius([MarkPoint(0.5, 0.5), MarkPoint(0.6, 0.5)], aspect: 2), 0.2, accuracy: 1e-9)
    }

    func testHitFindsTheNearestThenTheNewest() {
        let a = mark(.line, [0.1, 0.5, 0.9, 0.5], id: "a"), b = mark(.line, [0.1, 0.53, 0.9, 0.53], id: "b")
        let c = mark(.circle, [0.5, 0.2, 0.6, 0.2], id: "c"), twin = mark(.line, a.points, id: "twin")
        let empty = mark(.free, [], id: "empty")
        func hits(_ marks: [Mark], _ x: Double, _ y: Double) -> [String] { MarkRules.hits(marks, at: MarkPoint(x, y), aspect: 1, tolerance: 0.04) }
        XCTAssertEqual(hits([a, b, c, empty], 0.5, 0.52), ["b", "a"])
        XCTAssertEqual(hits([a, twin], 0.5, 0.5), ["twin", "a"])
        XCTAssertEqual(hits([c], 0.5, 0.3), ["c"], "on the ring")
        XCTAssertEqual(hits([c], 0.5, 0.2), [], "inside the ring is empty picture")
        XCTAssertEqual(hits([a], 0.97, 0.5), [], "past the end")
    }

    func testHandleUnderTheFinger() {
        let m = mark(.angle, [0.2, 0.2, 0.5, 0.5, 0.8, 0.2])
        XCTAssertEqual(MarkRules.handle(of: m, at: MarkPoint(0.51, 0.49), aspect: 1, tolerance: 0.05), 1)
        XCTAssertNil(MarkRules.handle(of: m, at: MarkPoint(0.35, 0.35), aspect: 1, tolerance: 0.05))
        XCTAssertEqual(MarkRules.handle(of: mark(.circle, [0.5, 0.5, 0.5, 0.5]), at: MarkPoint(0.5, 0.5), aspect: 1, tolerance: 0.05), 1)
        XCTAssertNil(MarkRules.handle(of: mark(.free, [0.2, 0.2, 0.3, 0.3]), at: MarkPoint(0.2, 0.2), aspect: 1, tolerance: 0.05))
    }

    func testMovingStaysInsideAndKeepsTheShape() {
        let m = mark(.line, [0.2, 0.4, 0.6, 0.8])
        near(MarkRules.moved(m, dx: 0.1, dy: -0.1).points, [0.3, 0.3, 0.7, 0.7])
        near(MarkRules.moved(m, dx: 5, dy: 5).points, [0.6, 0.6, 1, 1])
        near(MarkRules.moved(m, dx: -5, dy: -5).points, [0, 0, 0.4, 0.4])
    }

    func testMovingOnePoint() {
        near(MarkRules.movedPoint(mark(.line, [0.2, 0.4, 0.6, 0.8]), 1, to: MarkPoint(1.4, -2)).points, [0.2, 0.4, 1, 0])
        near(MarkRules.movedPoint(mark(.circle, [0.5, 0.5, 0.6, 0.5]), 0, to: MarkPoint(0.3, 0.4)).points, [0.3, 0.4, 0.4, 0.4])
        let m = mark(.line, [0.2, 0.4, 0.6, 0.8])
        XCTAssertEqual(MarkRules.movedPoint(m, 7, to: MarkPoint(0, 0)), m)
    }

    func testThinningDropsClosePointsAndCaps() {
        let close = [0, 0.001, 0.002, 0.05, 0.0999, 0.1].map { MarkPoint($0, 0) }
        XCTAssertEqual(MarkRules.thinned(close, aspect: 1).map(\.x), [0, 0.05, 0.1])
        let long = (0..<3000).map { MarkPoint(Double($0 % 2), Double($0) / 3000) }
        let thin = MarkRules.thinned(long, aspect: 1)
        XCTAssertEqual(thin.count, 200)
        XCTAssertEqual(thin.first, long.first)
        XCTAssertEqual(thin.last, long.last)
    }

    func testHeldStillBecomesStraight() {
        let bow = [MarkPoint(0.1, 0.1), MarkPoint(0.3, 0.4), MarkPoint(0.6, 0.2)]
        XCTAssertEqual(MarkRules.finished(.free, bow, aspect: 1, held: true, shortest: 0.03), [bow[0], bow[2]])
        XCTAssertEqual(MarkRules.finished(.free, bow, aspect: 1, held: false, shortest: 0.03), bow)
        let loop = bow + [bow[0]]
        XCTAssertEqual(MarkRules.finished(.free, loop, aspect: 1, held: true, shortest: 0.03), loop, "a closed loop is not lost")
    }

    func testTooShortMakesNothingAndPointsStayInside() {
        let tiny = [MarkPoint(0.5, 0.5), MarkPoint(0.51, 0.5)]
        for k in [MarkKind.line, .arrow, .circle, .free] { XCTAssertNil(MarkRules.finished(k, tiny, aspect: 1, shortest: 0.03)) }
        XCTAssertNil(MarkRules.finished(.angle, tiny, aspect: 1, shortest: 0.001), "an angle needs its second leg")
        XCTAssertEqual(MarkRules.finished(.line, [MarkPoint(0.5, 0.5), MarkPoint(1.7, .nan)], aspect: 1, shortest: 0.03), [MarkPoint(0.5, 0.5), MarkPoint(1, 0)])
    }
}
