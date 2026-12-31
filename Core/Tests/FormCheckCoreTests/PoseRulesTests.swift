import XCTest
@testable import FormCheckCore

// Measurements on invented joints.
final class PoseRulesTests: XCTestCase {
    /// Standing straight in a square picture: nose 0.1, neck 0.2, hips 0.5, knees 0.7, ankles 0.9.
    private func standing(x: Double = 0.5, down: Double = 0) -> [String: BodyPoint] {
        var j: [String: BodyPoint] = ["nose": .init(x, 0.1 + down), "neck": .init(x, 0.2 + down), "root": .init(x, 0.5 + down)]
        for s in ["left", "right"] {
            j[s + "Shoulder"] = .init(x, 0.2 + down); j[s + "Hip"] = .init(x, 0.5 + down)
            j[s + "Knee"] = .init(x, 0.7 + down); j[s + "Ankle"] = .init(x, 0.9 + down)
        }
        return j
    }

    func testKneeBend() {
        var j = standing()
        j["leftAnkle"] = .init(0.7, 0.7)
        let m = PoseRules.measures(j, aspect: 1)
        XCTAssertEqual(m.leftKnee!, 90, accuracy: 0.01)
        XCTAssertEqual(m.rightKnee!, 180, accuracy: 0.01)
        j["rightKnee"] = nil
        XCTAssertNil(PoseRules.measures(j, aspect: 1).rightKnee, "a joint that was not seen gives no figure")
    }

    func testThePicturesShapeCounts() {
        // 0.1 across in a picture twice as wide as tall is as long as 0.2 down.
        let j: [String: BodyPoint] = ["leftHip": .init(0.5, 0.5), "leftKnee": .init(0.5, 0.7), "leftAnkle": .init(0.6, 0.9)]
        XCTAssertEqual(PoseRules.measures(j, aspect: 2).leftKnee!, 135, accuracy: 0.01)
    }

    func testHipBend() {
        var j = standing()
        j["leftShoulder"] = .init(0.8, 0.5)
        XCTAssertEqual(PoseRules.measures(j, aspect: 1).leftHip!, 90, accuracy: 0.01)
    }

    func testElbowBend() {
        let j: [String: BodyPoint] = ["rightShoulder": .init(0.5, 0.2), "rightElbow": .init(0.5, 0.4), "rightWrist": .init(0.7, 0.2)]
        let m = PoseRules.measures(j, aspect: 1)
        XCTAssertEqual(m.rightElbow!, 45, accuracy: 0.01)
        XCTAssertNil(m.leftElbow)
    }

    func testLeanFromUpright() {
        XCTAssertEqual(PoseRules.measures(standing(), aspect: 1).lean!, 0, accuracy: 0.01)
        let right: [String: BodyPoint] = ["neck": .init(0.7, 0.3), "root": .init(0.5, 0.5)]
        XCTAssertEqual(PoseRules.measures(right, aspect: 1).lean!, 45, accuracy: 0.01)
        let lying: [String: BodyPoint] = ["neck": .init(0.2, 0.5), "root": .init(0.5, 0.5)]
        XCTAssertEqual(PoseRules.measures(lying, aspect: 1).lean!, -90, accuracy: 0.01)
    }

    func testWhereTheHeadIs() {
        let m = PoseRules.measures(["nose": .init(0.48, 0.21)], aspect: 1)
        XCTAssertEqual(m.head, BodyPoint(0.48, 0.21))
        XCTAssertEqual(PoseRules.words(m), "head 48% from the left and 21% from the top")
    }

    func testHeadMoveInPerCentOfTheBody() {
        // Nose to ankle is 0.8, so the body is 0.8 / 0.9 tall.
        let h = PoseRules.headMove([standing(), standing(x: 0.6), standing(down: 0.04)], aspect: 1)!
        XCTAssertEqual(h.sideways, 11.25, accuracy: 0.01)
        XCTAssertEqual(h.upDown, 4.5, accuracy: 0.01)
        XCTAssertNil(PoseRules.headMove([standing()], aspect: 1), "one picture shows no movement")
    }
}
