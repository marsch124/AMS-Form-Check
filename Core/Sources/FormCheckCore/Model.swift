import Foundation

// Everything AMS Form Check stores. One small file in iCloud (`formcheck.json`), merged record by record.
// The videos themselves are NOT in here: they stay in Photos, and a clip only points to its video.
// 🚨 A new stored field anywhere in here: raise `FormCheckData.currentFormat` by one in the same version.
// 🚨 Nothing real ever lives in this repository: every example, test and picture uses invented values.

/// What every record carries.
public extension Date {
    /// This time, but always later than `old`: another device's clock may run ahead, and a change made after
    /// seeing its version must still win over it.
    func after(_ old: Date) -> Date { self > old ? self : old.addingTimeInterval(0.002).toMillisecond }
}

public struct Meta: Codable, Equatable, Sendable {
    public var createdAt: Date
    public var modifiedAt: Date
    /// Removed records stay as a tombstone so the removal reaches the other devices.
    public var deletedAt: Date?
    public init(now: Date = .stamp) { createdAt = now; modifiedAt = now; deletedAt = nil }
    enum CodingKeys: String, CodingKey { case createdAt, modifiedAt, deletedAt }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        createdAt = try c.get(.createdAt, Date(timeIntervalSince1970: 0))
        modifiedAt = try c.get(.modifiedAt, createdAt)
        deletedAt = try c.opt(.deletedAt)
    }
    public mutating func touch(_ now: Date = .stamp) { modifiedAt = now.after(modifiedAt) }
}

/// The three sports, and "Other" for a movement of his own. Each has its own colour (never teal, never red).
public enum Sport: String, CaseIterable, Identifiable, Sendable {
    case golf, swim, run, other
    public var id: String { rawValue }
    public var title: String {
        switch self { case .golf: "Golf"; case .swim: "Swim"; case .run: "Run"; case .other: "Other" }
    }
    /// An SF Symbol.
    public var symbol: String {
        switch self { case .golf: "figure.golf"; case .swim: "figure.pool.swim"; case .run: "figure.run"; case .other: "figure.flexibility" }
    }
    /// Day colour and the brighter night colour.
    public var hex: String {
        switch self { case .golf: "2E7D3A"; case .swim: "2F62C9"; case .run: "B36A0E"; case .other: "7449C4" }
    }
    public var night: String {
        switch self { case .golf: "5FCB6E"; case .swim: "6FA0FF"; case .run: "F0A63C"; case .other: "A98BF0" }
    }
    /// The moment two clips are lined up at, in this sport's own word.
    public var momentWord: String {
        switch self { case .golf: "Impact"; case .swim: "Hand entry"; case .run: "Foot strike"; case .other: "Key moment" }
    }
    /// What "club, pace or place" is called for this sport.
    public var detailWord: String {
        switch self { case .golf: "Club"; case .swim: "Pace or pool"; case .run: "Pace or place"; case .other: "Detail" }
    }
}

/// Someone who is filmed. Each person has their own clips.
public struct Person: Record, Sendable {
    public static let kindName = "Person"
    public var id: String
    public var meta: Meta
    public var name: String
    public var order: Int
    public init(id: String = newID("p"), name: String, order: Int = 0, now: Date = .stamp) {
        self.id = id; meta = Meta(now: now); self.name = name; self.order = order
    }
    enum CodingKeys: String, CodingKey { case id, meta, name, order }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        meta = try c.get(.meta, Meta())
        name = try c.get(.name, ""); order = try c.get(.order, 0)
    }
}

/// A movement clips are kept under: "Driver", "Freestyle", "Run from the side".
public struct Movement: Record, Sendable {
    public static let kindName = "Movement"
    public var id: String
    public var meta: Meta
    public var sport: String
    public var name: String
    public var order: Int
    public init(id: String = newID("mv"), sport: Sport, name: String, order: Int = 0, now: Date = .stamp) {
        self.id = id; meta = Meta(now: now); self.sport = sport.rawValue; self.name = name; self.order = order
    }
    enum CodingKeys: String, CodingKey { case id, meta, sport, name, order }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        meta = try c.get(.meta, Meta())
        sport = try c.get(.sport, Sport.other.rawValue); name = try c.get(.name, ""); order = try c.get(.order, 0)
    }
    public var knownSport: Sport { Sport(rawValue: sport) ?? .other }
    public var title: String {
        let own = name.trimmingCharacters(in: .whitespaces)
        return own.isEmpty ? "Movement" : own
    }
}

/// The kinds of marks drawn on a clip.
public enum MarkKind: String, CaseIterable, Identifiable, Sendable {
    case line, angle, circle, free, arrow
    public var id: String { rawValue }
    public var title: String {
        switch self { case .line: "Line"; case .angle: "Angle"; case .circle: "Circle"; case .free: "Free"; case .arrow: "Arrow" }
    }
    public var symbol: String {
        switch self { case .line: "line.diagonal"; case .angle: "angle"; case .circle: "circle"; case .free: "scribble"; case .arrow: "arrow.up.right" }
    }
}

/// One mark on a clip. Its points are in parts of the picture: x and y from 0 (left, top) to 1 (right, bottom),
/// so a mark sits on the same spot of the picture on every screen size.
/// line and arrow: 2 points · angle: 3 points (end, corner, end) · circle: 2 points (centre, a point on the ring) · free: many.
public struct Mark: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: String
    /// x0, y0, x1, y1, …
    public var points: [Double]
    /// Index into `MarkPaint.all`.
    public var colour: Int
    public init(id: String = newID("m"), kind: MarkKind, points: [Double], colour: Int = 0) {
        self.id = id; self.kind = kind.rawValue; self.points = points; self.colour = colour
    }
    enum CodingKeys: String, CodingKey { case id, kind, points, colour }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.get(.id, newID("m"))
        kind = try c.get(.kind, MarkKind.line.rawValue); points = try c.get(.points, []); colour = try c.get(.colour, 0)
    }
    public var knownKind: MarkKind { MarkKind(rawValue: kind) ?? .line }
}

/// The colours a mark can have: bright enough to read on a video by day and by night. No teal; red is for alarms.
public enum MarkPaint {
    public static let all: [(name: String, hex: String)] = [
        ("Yellow", "F2C230"), ("Green", "5FDB73"), ("Blue", "6FA8FF"), ("White", "FFFFFF"), ("Pink", "F08BD6"), ("Orange", "F59A3D"),
    ]
    public static func hex(_ i: Int) -> String { all[min(max(i, 0), all.count - 1)].hex }
}

/// One clip: a pointer to a video in Photos, and everything Form Check knows about it.
public struct Clip: Record, Sendable {
    public static let kindName = "Clip"
    public var id: String
    public var meta: Meta
    public var personID: String
    public var movementID: String
    /// The video's name in iCloud Photos (the same on every device). Empty for an invented sample clip.
    public var cloudID: String
    /// Only for invented sample clips (pictures and tests): which drawn sample to play.
    public var sample: String
    public var takenAt: Date
    /// The length of the whole video in seconds, and its pictures per second, as measured when it came in.
    public var seconds: Double
    public var fps: Double
    /// The part that is played: start and end in seconds. `trimEnd` 0 = to the end. The video itself is never cut.
    public var trimStart: Double
    public var trimEnd: Double
    /// The moment two clips are lined up at (impact, foot strike, hand entry), in seconds; nil = not set.
    public var moment: Double?
    public var star: Bool
    public var note: String
    /// What he was working on ("elbow high").
    public var cue: String
    /// Club, pace or place.
    public var detail: String
    /// A model clip: a professional or a coach, to compare with. It is not counted as "last time".
    public var isModel: Bool
    public var marks: [Mark]
    public var marksHidden: Bool
    /// The last opinion he asked for, and when.
    public var opinion: String
    public var opinionAt: Date?
    /// "Keep" was answered when the app offered to remove this clip: it is not offered again before this day.
    public var keepUntil: Date?
    /// Three parts of a clip carry their own time of change, so lines drawn on the iPad and a star set on the iPhone
    /// both survive: the lines (`marks`, `marksHidden`), the cut (`trimStart`, `trimEnd`, `moment`) and the opinion.
    /// Everything else goes by `meta.modifiedAt`, which a change to one of the three does NOT raise.
    public var marksAt: Date
    public var cutAt: Date
    public var opinionSetAt: Date
    /// Golf: where three of the four stills stand, in seconds (start, top, finish; the fourth is `moment`). Empty = the
    /// app looks for them itself; filled once he has moved one. Belongs to the cut (`cutAt`).
    public var stills: [Double]
    /// How the name of a video starts that lives on the other person's iPhone (see `Together`).
    public static let guestMark = "shared:"
    /// A clip from the other person's iPhone: it can be looked at, never changed, and is never written to the file.
    public var isGuest: Bool { cloudID.hasPrefix(Clip.guestMark) }
    /// How the name of a video starts that only this device knows (Photos had no iCloud name for it yet).
    public static let localMark = "local:"

    public init(id: String = newID("c"), personID: String, movementID: String, cloudID: String = "", sample: String = "",
                takenAt: Date = .stamp, seconds: Double = 0, fps: Double = 0, now: Date = .stamp) {
        self.id = id; meta = Meta(now: now); self.personID = personID; self.movementID = movementID
        self.cloudID = cloudID; self.sample = sample; self.takenAt = takenAt.toMillisecond; self.seconds = seconds; self.fps = fps
        trimStart = 0; trimEnd = 0; moment = nil; star = false; note = ""; cue = ""; detail = ""; isModel = false
        marks = []; marksHidden = false; opinion = ""; opinionAt = nil; keepUntil = nil
        marksAt = now; cutAt = now; opinionSetAt = now; stills = []
    }
    enum CodingKeys: String, CodingKey {
        case id, meta, personID, movementID, cloudID, sample, takenAt, seconds, fps, trimStart, trimEnd, moment, star, note, cue,
             detail, isModel, marks, marksHidden, opinion, opinionAt, keepUntil, marksAt, cutAt, opinionSetAt, stills
    }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        meta = try c.get(.meta, Meta())
        personID = try c.get(.personID, ""); movementID = try c.get(.movementID, "")
        cloudID = try c.get(.cloudID, ""); sample = try c.get(.sample, "")
        takenAt = try c.get(.takenAt, meta.createdAt)
        seconds = try c.get(.seconds, 0); fps = try c.get(.fps, 0)
        trimStart = try c.get(.trimStart, 0); trimEnd = try c.get(.trimEnd, 0); moment = try c.opt(.moment)
        star = try c.get(.star, false); note = try c.get(.note, ""); cue = try c.get(.cue, ""); detail = try c.get(.detail, "")
        isModel = try c.get(.isModel, false)
        marks = try c.get(.marks, []); marksHidden = try c.get(.marksHidden, false)
        opinion = try c.get(.opinion, ""); opinionAt = try c.opt(.opinionAt); keepUntil = try c.opt(.keepUntil)
        // Absent: the record's own time.
        marksAt = try c.get(.marksAt, meta.modifiedAt)
        cutAt = try c.get(.cutAt, meta.modifiedAt)
        opinionSetAt = try c.get(.opinionSetAt, meta.modifiedAt)
        stills = try c.get(.stills, [])
    }

    private mutating func takeMarks(from o: Clip) { marks = o.marks; marksHidden = o.marksHidden; marksAt = o.marksAt }
    private mutating func takeCut(from o: Clip) { trimStart = o.trimStart; trimEnd = o.trimEnd; moment = o.moment; stills = o.stills; cutAt = o.cutAt }
    private mutating func takeOpinion(from o: Clip) { opinion = o.opinion; opinionAt = o.opinionAt; opinionSetAt = o.opinionSetAt }

    /// After a change: gives every part that differs from `old` the time `now`, and only those.
    public mutating func stampChanges(since old: Clip, now: Date = .stamp) {
        if marks != old.marks || marksHidden != old.marksHidden { marksAt = now.after(old.marksAt) }
        if trimStart != old.trimStart || trimEnd != old.trimEnd || moment != old.moment || stills != old.stills { cutAt = now.after(old.cutAt) }
        if opinion != old.opinion || opinionAt != old.opinionAt { opinionSetAt = now.after(old.opinionSetAt) }
        var rest = old
        rest.takeMarks(from: self); rest.takeCut(from: self); rest.takeOpinion(from: self)
        if rest != self { meta.modifiedAt = now.after(old.meta.modifiedAt) }
    }
    /// All three parts get the record's own time (after a copy was put back: the whole clip counts as changed then).
    /// `over` is the version it replaces, so that it wins over every part of that one.
    public mutating func stampParts(over old: Clip? = nil) {
        let now = meta.modifiedAt
        marksAt = old.map { now.after($0.marksAt) } ?? now
        cutAt = old.map { now.after($0.cutAt) } ?? now
        opinionSetAt = old.map { now.after($0.opinionSetAt) } ?? now
    }

    /// Two versions of one clip: the newer record wins, but each of the three parts comes from the side that changed
    /// it last. A video's iCloud name always wins over a name only one device knows.
    static func combined(_ winner: Clip, _ other: Clip) -> Clip {
        var out = winner
        if other.marksAt > winner.marksAt { out.takeMarks(from: other) }
        if other.cutAt > winner.cutAt { out.takeCut(from: other) }
        if other.opinionSetAt > winner.opinionSetAt { out.takeOpinion(from: other) }
        if winner.cloudID.hasPrefix(localMark), !other.cloudID.isEmpty, !other.cloudID.hasPrefix(localMark) { out.cloudID = other.cloudID }
        return out
    }
}

// MARK: - The whole file

public struct FormCheckData: Codable, Equatable, Sendable {
    public static let currentFormat = 2
    public var format: Int
    public var persons: [Person]
    public var movements: [Movement]
    public var clips: [Clip]
    /// Records this version could not read, kept exactly as they were in the file and written back untouched.
    public var unreadablePersons: [JSONValue]
    public var unreadableMovements: [JSONValue]
    public var unreadableClips: [JSONValue]

    public init(persons: [Person] = [], movements: [Movement] = [], clips: [Clip] = []) {
        format = FormCheckData.currentFormat
        self.persons = persons; self.movements = movements; self.clips = clips
        unreadablePersons = []; unreadableMovements = []; unreadableClips = []
    }
    enum CodingKeys: String, CodingKey { case format, persons, movements, clips }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        format = try c.get(.format, 1)
        let p: (items: [Person], unreadable: [JSONValue]) = try c.lossy(.persons)
        let m: (items: [Movement], unreadable: [JSONValue]) = try c.lossy(.movements)
        let k: (items: [Clip], unreadable: [JSONValue]) = try c.lossy(.clips)
        persons = p.items; unreadablePersons = p.unreadable
        movements = m.items; unreadableMovements = m.unreadable
        clips = k.items; unreadableClips = k.unreadable
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(max(format, FormCheckData.currentFormat), forKey: .format)
        var a = c.nestedUnkeyedContainer(forKey: .persons)
        for x in persons { try a.encode(x) }; for x in unreadablePersons { try a.encode(x) }
        var b = c.nestedUnkeyedContainer(forKey: .movements)
        for x in movements { try b.encode(x) }; for x in unreadableMovements { try b.encode(x) }
        var k = c.nestedUnkeyedContainer(forKey: .clips)
        for x in clips { try k.encode(x) }; for x in unreadableClips { try k.encode(x) }
    }

    /// A file written by a newer version of the app: this version shows it but never writes over it.
    public var isFromNewerVersion: Bool { format > FormCheckData.currentFormat }

    public var livePersons: [Person] { persons.filter { !$0.isRemoved }.sorted { ($0.order, $0.id) < ($1.order, $1.id) } }
    public var liveMovements: [Movement] { movements.filter { !$0.isRemoved }.sorted { ($0.order, $0.id) < ($1.order, $1.id) } }
    public var liveClips: [Clip] { clips.filter { !$0.isRemoved } }
    public func person(_ id: String) -> Person? { persons.first { $0.id == id && !$0.isRemoved } }
    public func movement(_ id: String) -> Movement? { movements.first { $0.id == id && !$0.isRemoved } }
    public func clip(_ id: String) -> Clip? { clips.first { $0.id == id && !$0.isRemoved } }

    /// For the screens only, never written: a movement or person that was removed on one device while another still
    /// had clips for it stays on show as long as a clip points to it, so no clip is hidden.
    public var keepingUsed: FormCheckData {
        var out = self
        let moves = Set(liveClips.map(\.movementID)), people = Set(liveClips.map(\.personID))
        for i in out.movements.indices where out.movements[i].isRemoved && moves.contains(out.movements[i].id) { out.movements[i].meta.deletedAt = nil }
        for i in out.persons.indices where out.persons[i].isRemoved && people.contains(out.persons[i].id) { out.persons[i].meta.deletedAt = nil }
        return out
    }

    /// Two copies of the file become one: the newest change of each record wins (a clip: see `Clip.combined`).
    public static func merged(_ a: FormCheckData, _ b: FormCheckData) -> FormCheckData {
        var out = a
        out.format = max(a.format, b.format)
        out.persons = mergeRecords(a.persons, b.persons)
        out.movements = mergeRecords(a.movements, b.movements)
        out.clips = mergeRecords(a.clips, b.clips, combine: Clip.combined)
        func both(_ x: [JSONValue], _ y: [JSONValue]) -> [JSONValue] {
            var kept: [JSONValue] = []
            for v in x + y where !kept.contains(v) { kept.append(v) }
            return kept
        }
        out.unreadablePersons = both(a.unreadablePersons, b.unreadablePersons)
        out.unreadableMovements = both(a.unreadableMovements, b.unreadableMovements)
        out.unreadableClips = both(a.unreadableClips, b.unreadableClips)
        return out
    }
}
