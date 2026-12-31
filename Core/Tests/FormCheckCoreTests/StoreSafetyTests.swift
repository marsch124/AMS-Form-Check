import XCTest
@testable import FormCheckCore

// Nothing is lost when two copies of the file meet or when a copy is put back. All values invented.
final class StoreSafetyTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    private let cal = Calendar(identifier: .gregorian)
    private func sample() -> FormCheckData { FormCheckData.sample(now: Date(timeIntervalSince1970: 1_798_000_000), calendar: cal) }

    func testTheNewestChangeWinsWhicheverCopyComesFirst() {
        var phone = Clip(id: "c1", personID: "p_1", movementID: "mv_driver", cloudID: "x", takenAt: t0, now: t0)
        let pad = phone
        phone.note = "Better"; phone.meta.modifiedAt = t0.addingTimeInterval(60)
        let a = FormCheckData.merged(FormCheckData(clips: [phone]), FormCheckData(clips: [pad]))
        let b = FormCheckData.merged(FormCheckData(clips: [pad]), FormCheckData(clips: [phone]))
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.clips[0].note, "Better")
    }

    private func both(_ a: Clip, _ b: Clip) -> Clip {
        let x = FormCheckData.merged(FormCheckData(clips: [a]), FormCheckData(clips: [b]))
        XCTAssertEqual(x, FormCheckData.merged(FormCheckData(clips: [b]), FormCheckData(clips: [a])), "the same whichever comes first")
        return x.clips[0]
    }

    func testLinesOnOneDeviceAndAStarOnAnotherBothSurvive() {
        let base = Clip(id: "c1", personID: "p_1", movementID: "mv_driver", takenAt: t0, now: t0)
        for (first, second) in [(60.0, 120.0), (120.0, 60.0)] {
            var pad = base, phone = base, mac = base
            pad.marks = [Mark(id: "m1", kind: .line, points: [0, 0, 1, 1])]; pad.stampChanges(since: base, now: t0.addingTimeInterval(first))
            phone.star = true; phone.stampChanges(since: base, now: t0.addingTimeInterval(second))
            mac.trimEnd = 2; mac.moment = 1; mac.stampChanges(since: base, now: t0.addingTimeInterval(90))
            XCTAssertEqual(pad.meta.modifiedAt, t0, "lines alone do not make the rest of the clip newer")
            let out = both(both(pad, phone), mac)
            XCTAssertEqual(out.marks.count, 1); XCTAssertTrue(out.star)
            XCTAssertEqual(out.trimEnd, 2); XCTAssertEqual(out.moment, 1)
            var asked = out
            asked.opinion = "Good"; asked.stampChanges(since: out, now: t0.addingTimeInterval(200))
            XCTAssertEqual(both(asked, phone).opinion, "Good")
        }
    }

    func testARemovalWinsOverLinesDrawnLater() {
        let base = Clip(id: "c1", personID: "p_1", movementID: "mv_driver", takenAt: t0, now: t0)
        var gone = base, drawn = base
        gone.meta.deletedAt = t0.addingTimeInterval(60); gone.meta.modifiedAt = t0.addingTimeInterval(60)
        drawn.marksHidden = true; drawn.stampChanges(since: base, now: t0.addingTimeInterval(120))
        XCTAssertTrue(both(gone, drawn).isRemoved)
    }

    func testAClipWithoutPartTimesTakesTheRecordsOwn() throws {
        let text = #"{"format":1,"clips":[{"id":"c1","meta":{"createdAt":"2026-12-01T10:00:00Z","modifiedAt":"2026-12-02T10:00:00Z"}}]}"#
        let c = try JSONDecoder.app.decode(FormCheckData.self, from: Data(text.utf8)).clips[0]
        XCTAssertEqual([c.marksAt, c.cutAt, c.opinionSetAt], Array(repeating: c.meta.modifiedAt, count: 3))
    }

    func testAnICloudNameWinsOverALocalOne() {
        var here = Clip(id: "c1", personID: "p_1", movementID: "mv_driver", cloudID: "local:1", takenAt: t0, now: t0)
        var there = here
        here.cloudID = "cloud-1"                                                    // not stamped
        there.note = "Better"; there.meta.modifiedAt = t0.addingTimeInterval(60)
        let out = both(here, there)
        XCTAssertEqual(out.cloudID, "cloud-1"); XCTAssertEqual(out.note, "Better")
    }

    func testARemovedMovementOrPersonStaysOnShowWhileAClipPointsToIt() {
        var d = Starter.data()
        for i in d.movements.indices { d.movements[i].meta.deletedAt = t0 }
        d.persons[1].meta.deletedAt = t0
        d.clips = [Clip(id: "c1", personID: "p_2", movementID: "mv_iron", takenAt: t0, now: t0)]
        XCTAssertEqual(d.keepingUsed.liveMovements.map(\.id), ["mv_iron"])
        XCTAssertNotNil(d.keepingUsed.person("p_2"))
        d.clips[0].meta.deletedAt = t0
        XCTAssertTrue(d.keepingUsed.liveMovements.isEmpty)
    }

    func testARemovedClipStaysRemoved() {
        var c = Clip(id: "c1", personID: "p_1", movementID: "mv_driver", takenAt: t0, now: t0)
        let old = c
        c.meta.deletedAt = t0.addingTimeInterval(60); c.meta.modifiedAt = t0.addingTimeInterval(60)
        let merged = FormCheckData.merged(FormCheckData(clips: [old]), FormCheckData(clips: [c]))
        XCTAssertTrue(merged.clips[0].isRemoved)
        XCTAssertTrue(merged.liveClips.isEmpty)
        XCTAssertFalse(merged.holdsNothing, "the tombstone is what carries the removal to the other devices")
    }

    func testAnUnreadableRecordIsKeptAsItIs() throws {
        let text = """
        {"format":1,"clips":[{"id":"ok","personID":"p_1","movementID":"mv_iron"},{"id":"odd","seconds":"long","star":7}]}
        """
        let d = try JSONDecoder.app.decode(FormCheckData.self, from: Data(text.utf8))
        XCTAssertEqual(d.clips.count, 1)
        XCTAssertEqual(d.unreadableClips.count, 1)
        let again = try JSONDecoder.app.decode(FormCheckData.self, from: JSONEncoder.app.encode(d))
        XCTAssertEqual(again.unreadableClips, d.unreadableClips, "written back untouched")
    }

    func testAFileFromANewerVersionIsKnown() throws {
        let d = try JSONDecoder.app.decode(FormCheckData.self, from: Data(#"{"format":3,"clips":[]}"#.utf8))
        XCTAssertTrue(d.isFromNewerVersion)
        XCTAssertFalse(FormCheckData().isFromNewerVersion)
        XCTAssertTrue(FormCheckData().holdsNothing)
    }

    func testTheSampleSurvivesTheFile() throws {
        let d = sample()
        let back = try JSONDecoder.app.decode(FormCheckData.self, from: JSONEncoder.app.encode(d))
        XCTAssertEqual(back, d)
        XCTAssertTrue(DataGuard.bytesHold(try JSONEncoder.app.encode(d), d))
    }

    func testPuttingACopyBackHoldsOnEveryDevice() {
        let copy = sample()
        var now = copy
        now.clips[0].note = "changed later"; now.clips[0].meta.modifiedAt = t0.addingTimeInterval(9_000_000)
        now.clips.append(Clip(id: "extra", personID: "p_1", movementID: "mv_putt", takenAt: t0, now: t0.addingTimeInterval(9_000_000)))
        let lines = copy.clips[0].marks
        now.clips[0].marks = []; now.clips[0].marksAt = t0.addingTimeInterval(9_000_000)
        var out = DataGuard.restored(copy: copy, current: now, now: t0.addingTimeInterval(9_500_000))
        for i in out.data.clips.indices { out.data.clips[i].stampParts() }          // as the store does
        XCTAssertEqual(out.removed, 1)
        let merged = FormCheckData.merged(now, out.data)     // another device still has the unwanted newer state
        XCTAssertNil(merged.clip("extra"))
        XCTAssertEqual(merged.clip(copy.clips[0].id)?.note, copy.clips[0].note)
        XCTAssertEqual(merged.clip(copy.clips[0].id)?.marks, lines)
    }

    func testTwoEmptyDevicesEndWithOneStarterList() {
        // The starter list has fixed ids and the oldest possible stamp: it never doubles and never wins over a change.
        var renamed = Starter.data().movements[0]
        renamed.name = "Driver off the tee"; renamed.meta.modifiedAt = t0
        let a = FormCheckData.merged(Starter.data(), FormCheckData(movements: [renamed]))
        let b = FormCheckData.merged(FormCheckData(movements: [renamed]), Starter.data())
        XCTAssertEqual(a.liveMovements.count, Starter.data().movements.count)
        XCTAssertEqual(a.movement("mv_driver")?.name, "Driver off the tee")
        XCTAssertEqual(b.movement("mv_driver")?.name, "Driver off the tee")
        XCTAssertEqual(a.livePersons.map(\.name), ["Martin", "Anna"])
    }

    /// The other device's clock runs ahead: a change made after seeing its version still wins.
    func testAChangeWinsOverAClockThatRunsAhead() {
        let ahead = Date(timeIntervalSince1970: 2_000_000_030), now = Date(timeIntervalSince1970: 2_000_000_000)
        var theirs = Clip(id: "c_x", personID: "p_1", movementID: "mv_driver", now: ahead)
        theirs.note = "theirs"; theirs.trimStart = 1
        var mine = theirs
        mine.note = "mine"; mine.trimStart = 2
        mine.stampChanges(since: theirs, now: now)
        let out = FormCheckData.merged(FormCheckData(clips: [theirs]), FormCheckData(clips: [mine])).clips[0]
        XCTAssertEqual(out.note, "mine")
        XCTAssertEqual(out.trimStart, 2)
    }
    func testARestoredCopyWinsOverAClockThatRunsAhead() {
        let ahead = Date(timeIntervalSince1970: 2_000_000_030), now = Date(timeIntervalSince1970: 2_000_000_000)
        let old = Clip(id: "c_x", personID: "p_1", movementID: "mv_driver", now: now)
        var newer = Clip(id: "c_x", personID: "p_1", movementID: "mv_driver", now: ahead)
        newer.note = "unwanted"
        let back = DataGuard.restored(copy: FormCheckData(clips: [old]), current: FormCheckData(clips: [newer]), now: now).data
        XCTAssertEqual(FormCheckData.merged(FormCheckData(clips: [newer]), back).clips[0].note, "")
    }
}
