import XCTest
@testable import FormCheckCore

// What Claude is told, and the sums. All invented.
final class OpinionRulesTests: XCTestCase {
    func testTheQuestionHoldsTheFacts() {
        let q = OpinionRules.question(OpinionFacts(sport: .golf, movement: "Driver", cue: "head still", detail: "Driver 10.5", note: "windy",
                                                   measures: ["left knee 150°", "", "left knee 170°"], headLine: "The head moved 4%."), pictures: 3)
        for fact in ["3 pictures", "time order", "amateur", "Golf", "Movement: Driver", "Club: Driver 10.5", "Working on: head still", "windy",
                     "Picture 1: left knee 150°", "Picture 3: left knee 170°", "The head moved 4%."] {
            XCTAssertTrue(q.contains(fact), fact)
        }
        XCTAssertFalse(q.contains("Picture 2:"), "nobody found there: no line")
        for rule in ["at most six short lines", "ONE thing to try", "cannot be judged", "No medical advice"] {
            XCTAssertTrue(OpinionRules.instructions.contains(rule), rule)
        }
    }

    func testEmptyFactsAreLeftOut() {
        let q = OpinionRules.question(OpinionFacts(sport: .run, movement: "Run", isModel: true), pictures: 8)
        XCTAssertFalse(q.contains("Working on")); XCTAssertFalse(q.contains("Measured"))
        XCTAssertTrue(q.contains("professional"))
    }

    func testTheAnswerIsTidied() {
        XCTAssertEqual(OpinionRules.tidy("- **Good:** balance\n\n• Try next time: slower\n"), "Good: balance\nTry next time: slower")
    }

    func testCostOfOneAnswer() { XCTAssertEqual(OpinionRules.cost(input: 5000, output: 1000), 0.04, accuracy: 0.000001) }

    func testMonthKey() {
        let d = Date(timeIntervalSince1970: 1_798_700_000)   // 31 Dec 2026
        XCTAssertEqual(OpinionRules.monthKey(d, timeZone: TimeZone(identifier: "UTC")!), "2026-12")
    }

    func testAnotherOneFitsUnderTheLimit() {
        XCTAssertTrue(OpinionRules.fits(spent: 0.37, limit: 5))
        XCTAssertFalse(OpinionRules.fits(spent: 4.99, limit: 5), "it could go over")
        XCTAssertTrue(OpinionRules.fits(spent: 4.99, limit: 10))
    }

    func testSpentLine() { XCTAssertEqual(OpinionRules.spentLine(spent: 0.37, limit: 5), "Spent this month: $0.37 of $5.00") }

    func testAQuestionWithoutAnAnswerCountsAsTheMostOneCanCost() {
        XCTAssertEqual(OpinionRules.mostForOne, 0.1576, accuracy: 0.000001)
        XCTAssertEqual(OpinionRules.guessedWords(OpinionRules.mostForOne),
                       "$0.16 was counted without an answer: counted as the most one question can cost.")
    }

    func testAPastedKeyIsCleaned() {
        XCTAssertEqual(OpinionRules.cleanKey("  sk-ant-invented-000000000000\n"), "sk-ant-invented-000000000000")
        XCTAssertNil(OpinionRules.cleanKey("hello"))
        XCTAssertNil(OpinionRules.cleanKey("sk-ant-admin-invented-0000000000"), "an admin key cannot ask Claude")
    }

    func testProblemsInPlainWords() {
        XCTAssertTrue(OpinionRules.problemWords(status: 401).contains("key"))
        XCTAssertTrue(OpinionRules.problemWords(status: 429).contains("Wait a minute"))
        XCTAssertTrue(OpinionRules.problemWords(status: 429, code: "enforced_spend_limit_reached").contains("spending limit"))
        XCTAssertTrue(OpinionRules.problemWords(status: 529).contains("busy"))
    }
}
