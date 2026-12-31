import XCTest
@testable import FormCheckCore

// Which clip is "last time", how two clips are lined up, and which clips are offered for removal. All invented.
final class RulesTests: XCTestCase {
    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private let now = Date(timeIntervalSince1970: 1_798_700_000)   // 31 Dec 2026
    private var data: FormCheckData { FormCheckData.sample(now: now, calendar: cal) }

    func testLastTimeIsTheSamePersonsOlderOwnClip() {
        let d = data
        let newest = d.clip("c_d1")!
        XCTAssertEqual(ClipRules.lastTime(before: newest, in: d)?.id, "c_d2", "17 days ago, not the model clip and not Anna's")
        XCTAssertNil(ClipRules.lastTime(before: d.clip("c_d4")!, in: d), "the oldest has no last time")
        XCTAssertEqual(ClipRules.partner(for: d.clip("c_d4")!, in: d)?.id, "c_d3", "then the nearest newer own clip stands beside it")
        var alone = d
        alone.clips.removeAll { ["c_d1", "c_d2", "c_d3"].contains($0.id) }
        XCTAssertEqual(ClipRules.partner(for: d.clip("c_d4")!, in: alone)?.id, "c_dm", "no other own clip: the model clip")
        XCTAssertNil(ClipRules.partner(for: d.clip("c_a1")!, in: d), "one clip and no model: nothing to put beside")
    }

    func testAMovementRowCountsOwnClipsOnly() {
        let s = ClipRules.summary(in: data, person: "p_1", movement: "mv_driver")
        XCTAssertEqual(s.count, 4, "the model clip is not counted")
        XCTAssertEqual(ClipRules.clips(in: data, person: "p_1", movement: "mv_driver").first?.id, "c_d1", "newest first")
        XCTAssertEqual(ClipRules.summary(in: data, person: "p_2", movement: "mv_driver").count, 0)
    }

    func testTheCutStaysInsideTheVideo() {
        XCTAssertEqual(Trim.range(start: 1, end: 0, length: 3).end, 3, "0 = to the end")
        let r = Trim.range(start: 2.95, end: 2.96, length: 3)
        XCTAssertGreaterThanOrEqual(r.end - r.start, 0.2 - 0.0001)
        XCTAssertLessThanOrEqual(r.end, 3)
        XCTAssertEqual(Trim.range(start: -4, end: 99, length: 3).start, 0)
        XCTAssertEqual(Trim.range(start: -4, end: 99, length: 3).end, 3)
    }

    func testTwoClipsMeetAtTheirMoment() {
        var a = Clip(id: "a", personID: "p", movementID: "m", seconds: 4), b = Clip(id: "b", personID: "p", movementID: "m", seconds: 2)
        a.moment = 3; b.moment = 0.5
        let span = Beside.span(a, b)
        XCTAssertEqual(span.from, -3, accuracy: 0.0001); XCTAssertEqual(span.to, 1.5, accuracy: 0.0001)
        XCTAssertEqual(Beside.time(in: a, at: 0), 3, accuracy: 0.0001)
        XCTAssertEqual(Beside.time(in: b, at: 0), 0.5, accuracy: 0.0001)
        XCTAssertEqual(Beside.time(in: b, at: -3), 0, accuracy: 0.0001, "a clip that has not begun stands on its first picture")
        XCTAssertEqual(Beside.time(in: a, at: 1.5), 4, accuracy: 0.0001, "and one that has run out on its last")
        b.moment = nil
        XCTAssertEqual(Beside.moment(of: b), 1, accuracy: 0.0001, "no moment set: the middle")
    }

    func testOnlyOldUnstarredOwnClipsAreOffered() {
        var d = data
        XCTAssertEqual(Keep.offered(in: d, today: now, calendar: cal).map(\.id), ["c_d4"], "120 days old, no star, not a model")
        d.clips[d.clips.firstIndex { $0.id == "c_d4" }!].star = true
        XCTAssertTrue(Keep.offered(in: d, today: now, calendar: cal).isEmpty)
        d = data
        d.clips[d.clips.firstIndex { $0.id == "c_d4" }!].keepUntil = Keep.askAgain(from: now, calendar: cal)
        XCTAssertTrue(Keep.offered(in: d, today: now, calendar: cal).isEmpty, "Keep was answered: quiet for three months")
        let later = cal.date(byAdding: .month, value: 4, to: now)!
        XCTAssertTrue(Keep.offered(in: d, today: later, calendar: cal).contains { $0.id == "c_d4" })
    }

    func testAnOldVideoBroughtInTodayIsNotOffered() {
        let old = cal.date(byAdding: .month, value: -8, to: now)!
        let d = FormCheckData(clips: [Clip(id: "in", personID: "p_1", movementID: "mv_iron", takenAt: old, now: now)])
        XCTAssertTrue(Keep.offered(in: d, today: now, calendar: cal).isEmpty)
        XCTAssertEqual(Keep.offered(in: d, today: cal.date(byAdding: .month, value: 4, to: now)!, calendar: cal).count, 1)
    }

    func testAVideoAnotherClipUsesStays() {
        let a = Clip(id: "a", personID: "p_1", movementID: "mv_iron", cloudID: "v1"), b = Clip(id: "b", personID: "p_2", movementID: "mv_iron", cloudID: "v1")
        let c = Clip(id: "c", personID: "p_1", movementID: "mv_iron", cloudID: "v2")
        var d = FormCheckData(clips: [a, b, c])
        XCTAssertEqual(ClipRules.videosToRemove([a, c], in: d).map(\.id), ["c"])
        XCTAssertEqual(ClipRules.videosToRemove([a, b], in: d).map(\.id), ["a", "b"], "both go: the video may go")
        d.clips[1].meta.deletedAt = now
        XCTAssertEqual(ClipRules.videosToRemove([a], in: d).map(\.id), ["a"], "a removed clip does not hold it")
    }

    func testWords() {
        XCTAssertEqual(Words.seconds(0.836), "0.84 s")
        XCTAssertEqual(Words.around(-0.3), "−0.30 s")
        XCTAssertEqual(Words.around(0.12), "+0.12 s")
        XCTAssertEqual(Words.clips(1), "1 clip"); XCTAssertEqual(Words.clips(12), "12 clips")
        XCTAssertEqual(Words.day(cal.date(from: DateComponents(year: 2026, month: 12, day: 28))!, today: now, calendar: cal), "28 Dec")
        XCTAssertEqual(Words.day(cal.date(from: DateComponents(year: 2025, month: 12, day: 28))!, today: now, calendar: cal), "28 Dec 2025")
    }
}
