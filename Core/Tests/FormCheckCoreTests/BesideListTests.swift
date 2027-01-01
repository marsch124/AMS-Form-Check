import XCTest
@testable import FormCheckCore

final class BesideListTests: XCTestCase {
    func testOwnThenOthersThenModelsAndNeverItself() {
        var d = FormCheckData()
        d.persons = [Person(id: "a", name: "One"), Person(id: "b", name: "Two", order: 1)]
        func clip(_ id: String, _ who: String, _ at: Double, move: String = "m") -> Clip {
            Clip(id: id, personID: who, movementID: move, takenAt: Date(timeIntervalSince1970: at))
        }
        var model = clip("model", "a", 5); model.isModel = true
        d.clips = [clip("me", "a", 30), clip("old", "a", 10), clip("new", "a", 20), clip("theirs", "b", 15), model, clip("elsewhere", "a", 40, move: "x")]
        let list = ClipRules.beside(d.clips[0], in: d)
        XCTAssertEqual(list.map(\.clip.id), ["new", "old", "theirs", "model"])
        XCTAssertEqual(list.map(\.section), ["Clips", "Clips", "Two", "Model clips"])
    }
}
