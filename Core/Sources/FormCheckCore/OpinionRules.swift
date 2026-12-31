import Foundation

// The rules of "Opinion": what Claude is told and asked, what an answer costs, and whether another fits under the limit.
// Nothing is sent from here.

/// The facts about one clip that go along with its pictures. No name of a person is in here, on purpose.
public struct OpinionFacts: Equatable, Sendable {
    public var sport: Sport
    public var movement: String
    public var cue: String
    public var detail: String
    public var note: String
    /// A clip of a professional or a coach, kept to compare with.
    public var isModel: Bool
    /// One line of measurements for each picture, in the same order; empty where nobody was found.
    public var measures: [String]
    public var headLine: String
    public init(sport: Sport, movement: String, cue: String = "", detail: String = "", note: String = "", isModel: Bool = false,
                measures: [String] = [], headLine: String = "") {
        self.sport = sport; self.movement = movement; self.cue = cue; self.detail = detail; self.note = note
        self.isModel = isModel; self.measures = measures; self.headLine = headLine
    }
}

public enum OpinionRules {
    // MARK: The model and its prices
    // Prices read on 31 Dec 2026 at platform.claude.com/docs/en/about-claude/pricing.
    // 🚨 Another model: change its three figures together.
    public static let model = "claude-opus-5-6"
    public static let dollarsPerMillionIn = 4.0
    public static let dollarsPerMillionOut = 20.0
    /// 🚨 This model always thinks before it writes, and its thinking counts here too. With only 500 the answer could
    /// come back empty (and be paid for). The answer itself is kept short by the words of the question.
    public static let maxTokens = 6000
    public static let maxPictures = 8

    // MARK: The question

    public static let instructions = """
    You look at still pictures from a short video of one person's movement and say what you see. The reader is an amateur of about 60 who does this for pleasure and is not technical.

    Answer with at most six short lines in plain everyday English, in this order:
    - what looks good
    - the one or two things that stand out
    - ONE thing to try next time, beginning with "Try next time:"
    - what cannot be judged from still pictures or from this camera angle, said honestly

    Speak to the reader as "you". Say only what the pictures show; when you are not sure, say so. When the reader names something to work on, say whether the pictures show it. Explain any technical word you use. No praise for the sake of praise. No medical advice, and nothing about injuries or health. Plain lines only: no headings, no bullets, no bold, no greeting.

    The measurements were made automatically on flat pictures and can be wrong; where they disagree with what you see, trust the picture. A straight knee, hip or elbow is 180°. How far the head moved means something only if the camera stood still and the person stayed in place.
    """

    /// The facts, sent after the pictures.
    public static func question(_ f: OpinionFacts, pictures: Int) -> String {
        func short(_ s: String) -> String { String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500)) }
        var out = ["The \(pictures) pictures above are in time order over one movement."]
        out.append(f.isModel ? "Filmed: a professional or a coach, kept as an example to learn from. Say what the reader can learn from it." : "Filmed: the reader, an amateur.")
        out.append("Sport: \(f.sport.title)")
        out.append("Movement: \(short(f.movement))")
        if !short(f.detail).isEmpty { out.append("\(f.sport.detailWord): \(short(f.detail))") }
        if !short(f.cue).isEmpty { out.append("Working on: \(short(f.cue))") }
        if !short(f.note).isEmpty { out.append("The reader's note: \(short(f.note))") }
        let lines = f.measures.enumerated().filter { !$0.element.isEmpty }.map { "Picture \($0.offset + 1): \($0.element)" }
        if !lines.isEmpty { out.append("Measured on the pictures:"); out += lines }
        if !f.headLine.isEmpty { out.append(f.headLine) }
        return out.joined(separator: "\n")
    }

    /// The answer as it is shown and kept: no empty lines, no bullets or stars that slipped in.
    public static func tidy(_ answer: String) -> String {
        answer.replacingOccurrences(of: "**", with: "").split(whereSeparator: \.isNewline).map { line in
            var s = line.trimmingCharacters(in: .whitespaces)
            for mark in ["- ", "• ", "* ", "# ", "## "] where s.hasPrefix(mark) { s = String(s.dropFirst(mark.count)); break }
            return s.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Money

    /// What one answer cost, in dollars, from the tokens it reports.
    public static func cost(input: Int, output: Int) -> Double {
        (Double(max(input, 0)) * dollarsPerMillionIn + Double(max(output, 0)) * dollarsPerMillionOut) / 1_000_000
    }
    /// The most one more opinion can cost: eight pictures of 768 by 768 (about 800 tokens each), the words, the longest answer.
    public static var mostForOne: Double { cost(input: maxPictures * 800 + 3000, output: maxTokens) }
    public static func fits(spent: Double, limit: Int) -> Bool { spent + mostForOne <= Double(limit) }

    /// The small print when a question went out but no answer said what it cost (cancelled, too slow, broken off).
    public static func guessedWords(_ dollars: Double) -> String {
        "\(money(dollars)) was counted without an answer: counted as the most one question can cost."
    }

    public static let limits = [2, 5, 10]
    public static let usualLimit = 5

    /// "2026-12", in the calendar everybody here uses, whatever the device is set to.
    public static func monthKey(_ date: Date, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = timeZone
        return String(Day.text(date, calendar: cal).prefix(7))
    }
    public static func money(_ dollars: Double) -> String { String(format: "$%.2f", dollars) }
    public static func spentLine(spent: Double, limit: Int) -> String { "Spent this month: \(money(spent)) of \(money(Double(limit)))" }
    public static func limitWords(spent: Double, limit: Int) -> String {
        "This month's limit is reached: \(money(spent)) of \(money(Double(limit))) is spent, and one more opinion could go over it. Raise it in Settings › Opinion, or wait until the 1st."
    }

    // MARK: The key

    /// The pasted key without stray spaces; nil when it cannot be a key for asking Claude.
    public static func cleanKey(_ pasted: String) -> String? {
        let k = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.hasPrefix("sk-ant-"), !k.hasPrefix("sk-ant-admin"), k.count > 20,
              k.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { return nil }
        return k
    }

    // MARK: When Anthropic says no

    /// Plain words for an answer that was not an opinion. `code` is the finer reason Anthropic sometimes gives.
    public static func problemWords(status: Int, code: String? = nil) -> String {
        switch status {
        case 401: return "Anthropic does not accept the key. Paste it again in Settings › Opinion, or make a new one at console.anthropic.com."
        case 402: return "Your Anthropic account has a payment problem or no credit left. Look under Billing at console.anthropic.com."
        case 403: return "This key is not allowed to ask Claude. Make a new one at console.anthropic.com and paste it in Settings › Opinion."
        case 404: return "Claude could not be reached with this key: the model Form Check uses is not open to it. A newer version of Form Check may help."
        case 429 where code == "enforced_spend_limit_reached": return "Your Anthropic account has reached its own spending limit for the month. You can look at it at console.anthropic.com."
        case 429: return "Too many questions in a short time. Wait a minute, then ask again."
        case 529: return "Claude is very busy right now. Try again in a few minutes."
        case 504: return "Claude took too long to answer. Try again."
        case 500...: return "Anthropic has a problem at the moment. Try again in a few minutes."
        case 413: return "The pictures were too large to send. Cut the clip shorter and try again."
        default: return "Anthropic did not take the question. Check that your account has credit at console.anthropic.com, then try again."
        }
    }
}
