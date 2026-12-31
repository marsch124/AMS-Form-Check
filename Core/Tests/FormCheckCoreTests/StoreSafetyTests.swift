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
        let d = try JSONDecoder.app.decode(FormCheckData.self, from: Data(#"{"format":2,"clips":[]}"#.utf8))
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
        let out = DataGuard.restored(copy: copy, current: now, now: t0.addingTimeInterval(9_500_000))
        XCTAssertEqual(out.removed, 1)
        let merged = FormCheckData.merged(now, out.data)     // another device still has the unwanted newer state
        XCTAssertNil(merged.clip("extra"))
        XCTAssertEqual(merged.clip(copy.clips[0].id)?.note, copy.clips[0].note)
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
}
