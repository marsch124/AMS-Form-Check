import XCTest
@testable import FormCheckCore

final class SwingRulesTests: XCTestCase {
    /// Eight seconds of soft noise with sounds put in: (when, how loud, how long it rings).
    private func heard(_ sounds: [(at: Double, loud: Float, rings: Double)], clockStart: Double = 500) -> HitFinder {
        let rate = 48_000.0
        var all = [Float](repeating: 0, count: Int(8 * rate))
        var seed: UInt32 = 7
        for i in all.indices { seed = seed &* 1_664_525 &+ 1_013_904_223; all[i] = (Float(seed >> 16) / 65_536 - 0.5) * 0.01 }
        for s in sounds {
            for i in 0..<Int(s.rings * rate) where Int(s.at * rate) + i < all.count {
                let fade = s.rings < 0.1 ? Float(exp(-Double(i) / rate / (s.rings / 5))) : 1
                all[Int(s.at * rate) + i] += s.loud * fade * Float(sin(Double(i) * 0.4))
            }
        }
        var f = HitFinder()
        for start in stride(from: 0, to: all.count, by: 1024) {
            Array(all[start..<min(start + 1024, all.count)]).withUnsafeBufferPointer { f.add($0, rate: rate, at: clockStart + Double(start) / rate) }
        }
        return f
    }

    func testTheHitIsFoundAndToldFromOtherSounds() throws {
        // The start tone, a voice, a neighbour's softer hit, his own hit.
        let f = heard([(0, 0.7, 0.7), (2, 0.5, 0.9), (3.5, 0.15, 0.03), (5, 0.8, 0.03)])
        XCTAssertEqual(try XCTUnwrap(f.hit(from: 500)), 5, accuracy: 0.02)
        // The film began half a second after listening did.
        XCTAssertEqual(try XCTUnwrap(f.hit(from: 500.5)), 4.5, accuracy: 0.02)
        XCTAssertNil(heard([(0, 0.7, 0.7), (3, 0.5, 1)]).hit(from: 500), "a tone and a voice are no hit")
        XCTAssertNil(HitFinder().hit(from: 0))
        XCTAssertNotNil(heard([(4, 0.09, 0.03)]).hit(from: 500), "a soft putt in a quiet place")
    }

    func testTheCutLiesAroundTheHit() {
        var c = Clip(personID: "p", movementID: "m", seconds: 8)
        Swing.cut(&c, at: 5)
        XCTAssertEqual([c.trimStart, c.trimEnd, c.moment!], [2.5, 6.7, 5])
        Swing.cut(&c, at: 7.5)
        XCTAssertEqual(c.trimEnd, 0, "to the end")
        let before = c
        Swing.cut(&c, at: 9)
        XCTAssertEqual(c, before, "outside the video")
    }

    func testTheFourStillsFollowTheHands() {
        var c = Clip(personID: "p", movementID: "m", seconds: 8)
        Swing.cut(&c, at: 4)
        // Still until 2.9, back to the top at 3.7, down to 4.0, through to 4.8, then still.
        func way(_ t: Double) -> Double { t < 2.9 ? 0 : t < 3.7 ? (t - 2.9) / 0.8 * 0.4 : t < 4 ? (4 - t) / 0.3 * 0.4 : min((t - 4) / 0.8, 1) * 0.5 }
        var hands = stride(from: 1.6, through: 5.6, by: 0.08).map { Swing.Hands(time: $0, x: 0.5, y: 0.6 - way($0)) }
        hands[5].y = 0.1       // one picture where the wrong hand was seen
        let s = Swing.stills(of: c, hands: hands)
        XCTAssertEqual(s[0], 2.95, accuracy: 0.12); XCTAssertEqual(s[1], 3.7, accuracy: 0.1)
        XCTAssertEqual(s[2], 4); XCTAssertEqual(s[3], 4.78, accuracy: 0.1)
        // Nobody seen: the usual times, in order and inside the cut.
        let usual = Swing.stills(of: c)
        XCTAssertEqual(usual, usual.sorted()); XCTAssertGreaterThanOrEqual(usual[0], c.trimStart); XCTAssertLessThanOrEqual(usual[3], c.trimEnd)
        c.stills = [2.6, 3.6, 5]
        XCTAssertEqual(Swing.stills(of: c, hands: hands), [2.6, 3.6, 4, 5], "what he set himself wins")
    }

    func testATapAtTheEndOfTheFilmIsNotTheHit() {
        var f = HitFinder()
        let rate = 8000.0
        var sound = [Float](repeating: 0.004, count: Int(6 * rate))
        for k in 0..<40 { sound[Int(3 * rate) + k] = 0.3; sound[Int(4.9 * rate) + k] = 0.9 }
        sound.withUnsafeBufferPointer { f.add($0, rate: rate, at: 10) }
        XCTAssertEqual(f.hit(from: 10)!, 4.892, accuracy: 0.02)
        XCTAssertEqual(f.hit(from: 10, length: 5)!, 2.992, accuracy: 0.02)
    }
    func testANewMomentForgetsMovedStills() {
        var c = Clip(personID: "p_1", movementID: "mv_driver", seconds: 5)
        c.moment = 2; c.stills = [1, 1.7, 3]
        Swing.setMoment(&c, to: 2.05); XCTAssertEqual(c.stills.count, 3)
        Swing.setMoment(&c, to: 2.6); XCTAssertTrue(c.stills.isEmpty); XCTAssertEqual(c.moment, 2.6)
        XCTAssertFalse(Swing.cut(&c, at: 9))
    }
}
