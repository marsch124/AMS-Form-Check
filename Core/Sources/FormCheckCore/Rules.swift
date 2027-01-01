import Foundation

// The rules of AMS Form Check that need no screen and no disk: the starter list, which clip is "last time",
// how two clips are lined up, which clips are offered for removal, and the words for a clip's time and age.

public enum Starter {
    /// What a brand-new, empty file is filled with. The ids are fixed, so two devices that both start empty
    /// end up with ONE set, not two.
    public static func data(now: Date = Date(timeIntervalSince1970: 0)) -> FormCheckData {
        let people = [Person(id: "p_1", name: "Martin", order: 0, now: now), Person(id: "p_2", name: "Anna", order: 1, now: now)]
        let list: [(String, Sport, String)] = [
            ("mv_driver", .golf, "Driver"), ("mv_iron", .golf, "Iron"), ("mv_wedge", .golf, "Wedge"), ("mv_putt", .golf, "Putt"),
            ("mv_freestyle", .swim, "Freestyle"),
            ("mv_run_side", .run, "From the side"), ("mv_run_behind", .run, "From behind"),
        ]
        let moves = list.enumerated().map { Movement(id: $1.0, sport: $1.1, name: $1.2, order: $0, now: now) }
        return FormCheckData(persons: people, movements: moves)
    }
}

public enum ClipRules {
    /// One person's clips of one movement, newest first. Model clips are in the list too.
    public static func clips(in data: FormCheckData, person: String, movement: String) -> [Clip] {
        data.liveClips.filter { $0.personID == person && $0.movementID == movement }
            .sorted { ($0.takenAt, $0.id) > ($1.takenAt, $1.id) }
    }
    /// Model clips of a movement belong to everyone: a professional's swing is the same for both.
    public static func models(in data: FormCheckData, movement: String) -> [Clip] {
        data.liveClips.filter { $0.movementID == movement && $0.isModel }.sorted { ($0.takenAt, $0.id) > ($1.takenAt, $1.id) }
    }
    /// The clips that can stand beside one, in the order they are offered: his own ("Clips"), then the other
    /// people's of the same movement under their names, newest first, then the model clips. Never the clip itself.
    public static func beside(_ clip: Clip, in data: FormCheckData) -> [(section: String, clip: Clip)] {
        let own = clips(in: data, person: clip.personID, movement: clip.movementID).filter { $0.id != clip.id && !$0.isModel }
        let others = data.liveClips.filter { $0.movementID == clip.movementID && $0.personID != clip.personID && !$0.isModel }.sorted { $0.takenAt > $1.takenAt }
        var out = own.map { (section: "Clips", clip: $0) }
        for p in data.livePersons { out += others.filter { $0.personID == p.id }.map { (section: p.name, clip: $0) } }
        out += models(in: data, movement: clip.movementID).filter { $0.id != clip.id }.map { (section: "Model clips", clip: $0) }
        return out
    }
    /// "Last time": the same person's newest own clip of the same movement taken BEFORE this one. Never a model clip.
    public static func lastTime(before clip: Clip, in data: FormCheckData) -> Clip? {
        data.liveClips.filter {
            $0.id != clip.id && $0.personID == clip.personID && $0.movementID == clip.movementID && !$0.isModel
                && ($0.takenAt, $0.id) < (clip.takenAt, clip.id)
        }.max { ($0.takenAt, $0.id) < ($1.takenAt, $1.id) }
    }
    /// What "Beside" opens with: last time; for the oldest clip the nearest newer own one; else the newest model
    /// clip; else nothing.
    public static func partner(for clip: Clip, in data: FormCheckData) -> Clip? {
        lastTime(before: clip, in: data) ?? nextOwn(after: clip, in: data) ?? models(in: data, movement: clip.movementID).first { $0.id != clip.id }
    }
    private static func nextOwn(after clip: Clip, in data: FormCheckData) -> Clip? {
        clips(in: data, person: clip.personID, movement: clip.movementID)
            .last { !$0.isModel && ($0.takenAt, $0.id) > (clip.takenAt, clip.id) }
    }
    /// Of the clips about to be removed: those whose video may go from Photos too. A video that a clip outside the
    /// removed ones still uses stays.
    public static func videosToRemove(_ clips: [Clip], in data: FormCheckData) -> [Clip] {
        let going = Set(clips.map(\.id))
        let used = Set(data.liveClips.filter { !going.contains($0.id) }.map(\.cloudID))
        return clips.filter { !$0.cloudID.isEmpty && !used.contains($0.cloudID) }
    }
    /// How many clips, and the newest day, for a movement row.
    public static func summary(in data: FormCheckData, person: String, movement: String) -> (count: Int, newest: Date?) {
        let own = clips(in: data, person: person, movement: movement).filter { !$0.isModel }
        return (own.count, own.first?.takenAt)
    }
}

/// The part of a clip that is played.
public enum Trim {
    /// Start and end in seconds, always inside the video and at least `least` long.
    public static func range(start: Double, end: Double, length: Double, least: Double = 0.2) -> (start: Double, end: Double) {
        guard length > 0 else { return (0, 0) }
        var s = min(max(start, 0), length)
        var e = end <= 0 ? length : min(max(end, 0), length)
        if e - s < least { e = min(length, s + least); s = max(0, e - least) }
        return (s, e)
    }
    public static func range(of clip: Clip, length: Double? = nil) -> (start: Double, end: Double) {
        range(start: clip.trimStart, end: clip.trimEnd, length: length ?? clip.seconds)
    }
}

/// Two clips side by side: both run on one shared clock that is 0 at the moment they are lined up at.
public enum Beside {
    /// The moment of a clip: the one he set, else the middle of the played part.
    public static func moment(of clip: Clip, length: Double? = nil) -> Double {
        let r = Trim.range(of: clip, length: length)
        if let m = clip.moment { return min(max(m, r.start), r.end) }
        return (r.start + r.end) / 2
    }
    /// The shared clock runs from `from` (negative: before the moment) to `to`; both clips have a picture for
    /// every time in it… as far as one of them has. A clip that has run out stands still on its last picture.
    public static func span(_ a: Clip, _ b: Clip, lengthA: Double? = nil, lengthB: Double? = nil) -> (from: Double, to: Double) {
        let ra = Trim.range(of: a, length: lengthA), rb = Trim.range(of: b, length: lengthB)
        let ma = moment(of: a, length: lengthA), mb = moment(of: b, length: lengthB)
        return (min(ra.start - ma, rb.start - mb), max(ra.end - ma, rb.end - mb))
    }
    /// Where a clip stands when the shared clock shows `t`.
    public static func time(in clip: Clip, at t: Double, length: Double? = nil) -> Double {
        let r = Trim.range(of: clip, length: length)
        return min(max(moment(of: clip, length: length) + t, r.start), r.end)
    }
}

/// "Starred ones for good; the rest are offered for removal after 3 months."
public enum Keep {
    public static let months = 3
    /// Clips that are offered for removal today: not starred, not a model, filmed AND added more than three months
    /// ago (an old video brought in today is not offered), and not answered with "Keep" in the last three months. Oldest first.
    public static func offered(in data: FormCheckData, today: Date = Date(), calendar: Calendar = .current) -> [Clip] {
        guard let limit = calendar.date(byAdding: .month, value: -months, to: today) else { return [] }
        return data.liveClips.filter { c in
            !c.isGuest && !c.star && !c.isModel && max(c.takenAt, c.meta.createdAt) < limit && (c.keepUntil.map { $0 <= today } ?? true)
        }.sorted { ($0.takenAt, $0.id) < ($1.takenAt, $1.id) }
    }
    /// "Keep" was answered today: ask again in three months.
    public static func askAgain(from today: Date = Date(), calendar: Calendar = .current) -> Date {
        (calendar.date(byAdding: .month, value: months, to: today) ?? today).toMillisecond
    }
}

public enum Words {
    /// "0.84 s"
    public static func seconds(_ t: Double) -> String { String(format: "%.2f s", max(0, t)) }
    /// "+0.12 s" / "−0.30 s" around the moment.
    public static func around(_ t: Double) -> String {
        abs(t) < 0.005 ? "0.00 s" : (t < 0 ? "−" : "+") + String(format: "%.2f s", abs(t))
    }
    /// "28 Dec" in this year, "28 Dec 2025" in another.
    public static func day(_ date: Date, today: Date = Date(), calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_GB")
        f.dateFormat = calendar.component(.year, from: date) == calendar.component(.year, from: today) ? "d MMM" : "d MMM yyyy"
        return f.string(from: date)
    }
    /// "1 clip" / "12 clips"
    public static func clips(_ n: Int) -> String { n == 1 ? "1 clip" : "\(n) clips" }
    /// The slow speeds, as he reads them.
    public static let speeds: [(rate: Double, word: String)] = [(0.125, "⅛"), (0.25, "¼"), (0.5, "½"), (1, "1")]
}
