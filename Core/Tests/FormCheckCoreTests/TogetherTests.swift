import XCTest
@testable import FormCheckCore

final class TogetherTests: XCTestCase {
    private func clip(_ id: String, days: Double, cloud: String = "x") -> Clip {
        let day = Date(timeIntervalSince1970: 1_790_000_000 - days * 86_400)
        return Clip(id: id, personID: "p_2", movementID: "mv_own", cloudID: cloud, takenAt: day, seconds: 8, fps: 240, now: day)
    }
    private let today = Date(timeIntervalSince1970: 1_790_000_000)

    func testOnlyHisOwnRecentOrStarredClipsAreSent() {
        var star = clip("star", days: 400); star.star = true
        var model = clip("model", days: 1); model.isModel = true
        var gone = clip("gone", days: 1); gone.meta.deletedAt = today
        let d = FormCheckData(clips: [clip("new", days: 1), clip("old", days: 200), star, model, gone, clip("guest", days: 1, cloud: "shared:guest")])
        XCTAssertEqual(Together.toShare(in: d, today: today).map(\.id), ["new", "star"])
        // Taken back: removed or too old. "elsewhere" came from another device of his and is not known here yet.
        XCTAssertEqual(Together.toTakeBack(sent: ["new", "old", "gone", "elsewhere"], in: d, today: today), ["old", "gone"])
    }

    func testAPersonWhoCameWithASharedClipIsKeptForHisOwnClips() {
        var lisa = FormCheckData.sample(now: today).persons.first ?? Person(id: "x", name: "x")
        lisa.id = "p_lisa"
        var mine = clip("mine", days: 1); mine.personID = "p_lisa"
        let guest = SharedClip(clip: clip("g", days: 1, cloud: "shared:g"), person: lisa, movement: nil)
        XCTAssertEqual(Together.borrowed(by: FormCheckData(clips: [mine]), from: [guest]).persons.map(\.id), ["p_lisa"])
        XCTAssertTrue(Together.borrowed(by: FormCheckData(clips: [clip("b", days: 1)]), from: [guest]).persons.isEmpty)
    }

    func testADamagedRecordIsBroughtIntoLimits() {
        var c = clip("a", days: 1)
        c.seconds = 1e300; c.moment = -1e308; c.stills = [1, 2]
        c.marks = [Mark(kind: .angle, points: [1e308, -1e308, 0.5, 0.5, 0, 1])]
        let p = SharedClip(clip: c, person: nil, movement: nil).cleaned.clip
        XCTAssertEqual(p.seconds, 14_400); XCTAssertEqual(p.moment, 0); XCTAssertTrue(p.stills.isEmpty)
        XCTAssertEqual(p.marks[0].points, [2, -1, 0.5, 0.5, 0, 1])
    }

    func testAPackedClipKeepsItsMomentsAndDropsTheOpinion() {
        var c = clip("a", days: 1)
        Swing.cut(&c, at: 5); c.stills = [3, 4.7, 6]; c.opinion = "secret"
        let p = Together.packed(c, in: FormCheckData(clips: [c])).clip
        XCTAssertTrue(p.isGuest); XCTAssertEqual(p.opinion, "")
        // Sent from 2.2 (the cut at 2.5, less 0.3).
        XCTAssertEqual(p.trimStart, 0.3, accuracy: 0.001); XCTAssertEqual(p.moment!, 2.8, accuracy: 0.001)
        XCTAssertEqual(p.trimEnd, 4.5, accuracy: 0.001); XCTAssertEqual(p.stills[1], 2.5, accuracy: 0.001)
        XCTAssertEqual(p.seconds, 4.8, accuracy: 0.001)
    }

    func testGuestsJoinTheListAndNeverReplaceHisOwn() {
        let own = FormCheckData(persons: Starter.data().persons, movements: Starter.data().movements, clips: [clip("a", days: 1)])
        var twin = clip("a", days: 1, cloud: "shared:a"); twin.note = "other"
        let g = clip("b", days: 100, cloud: "shared:b")
        let all = Together.joined(own, [SharedClip(clip: twin, person: nil, movement: nil),
                                        SharedClip(clip: g, person: Person(id: "p_2", name: "Other"), movement: Movement(id: "mv_own", sport: .golf, name: "Chip"))])
        XCTAssertEqual(all.liveClips.count, 2); XCTAssertEqual(all.clip("a")?.note, "")
        XCTAssertEqual(all.person("p_2")?.name, "Anna"); XCTAssertEqual(all.movement("mv_own")?.title, "Chip")
        XCTAssertTrue(Keep.offered(in: all, today: today).isEmpty, "her clips are never offered for removal here")
    }

    func testTheStillsTravelWithTheCut() throws {
        var a = clip("a", days: 1), b = a
        a.stills = [1, 2, 3]; a.cutAt = today
        b.note = "x"; b.meta.modifiedAt = today
        XCTAssertEqual(FormCheckData.merged(FormCheckData(clips: [a]), FormCheckData(clips: [b])).clips[0].stills, [1, 2, 3])
        let old = try JSONDecoder.app.decode(FormCheckData.self, from: Data(#"{"format":1,"persons":[],"movements":[],"clips":[{"id":"z"}]}"#.utf8))
        XCTAssertEqual(old.clips[0].stills, []); XCTAssertFalse(old.isFromNewerVersion)
    }
}
