import Foundation

// Two people, each with their own iCloud: what one sends of a clip, and how the clips of the other join the list.

/// What travels with a video: the clip, and the person and movement it belongs to (the other one may not have them).
public struct SharedClip: Codable, Equatable, Sendable, Identifiable {
    public var clip: Clip
    public var person: Person?
    public var movement: Movement?
    public var id: String { clip.id }
    public init(clip: Clip, person: Person?, movement: Movement?) { self.clip = clip; self.person = person; self.movement = movement }
    /// When anything in it changed last: only something newer is sent again.
    /// What came from the other iPhone, brought into sound limits: a damaged record must not stop this app.
    public var cleaned: SharedClip {
        func within(_ v: Double, _ low: Double, _ high: Double) -> Double { v.isFinite ? min(max(v, low), high) : low }
        var out = self
        let s = within(clip.seconds, 0, 14_400)
        out.clip.seconds = s
        out.clip.fps = within(clip.fps, 0, 1000)
        out.clip.trimStart = within(clip.trimStart, 0, s); out.clip.trimEnd = within(clip.trimEnd, 0, s)
        out.clip.moment = clip.moment.map { within($0, 0, s) }
        out.clip.stills = clip.stills.count == 3 ? clip.stills.map { within($0, 0, s) } : []
        out.clip.marks = clip.marks.prefix(60).map { m in
            var m = m
            m.points = m.points.prefix(4000).map { within($0, -1, 2) }
            return m
        }
        out.clip.note = String(clip.note.prefix(2000)); out.clip.cue = String(clip.cue.prefix(200)); out.clip.detail = String(clip.detail.prefix(200))
        return out
    }
    public var changedAt: Date { max(clip.meta.modifiedAt, clip.marksAt, clip.cutAt) }
}

public enum Together {
    /// What is sent: his own filmed clips of the last three months, and starred ones however old. Never a model
    /// clip (it is not his film), never one that came from the other person.
    public static func toShare(in data: FormCheckData, today: Date = Date(), calendar: Calendar = .current) -> [Clip] {
        let limit = calendar.date(byAdding: .month, value: -Keep.months, to: today) ?? today
        return data.liveClips.filter { c in
            c.sample.isEmpty && !c.cloudID.isEmpty && !c.isGuest && !c.isModel && (c.star || max(c.takenAt, c.meta.createdAt) >= limit)
        }.sorted { ($0.takenAt, $0.id) > ($1.takenAt, $1.id) }
    }

    /// Which of the clips he has sent are taken back: removed here, or no longer among those that are sent. One this
    /// device does not know at all may have come from another device of his, so it stays.
    public static func toTakeBack(sent: [String], in data: FormCheckData, today: Date = Date(), calendar: Calendar = .current) -> [String] {
        let wanted = Set(toShare(in: data, today: today, calendar: calendar).map(\.id)), known = Set(data.clips.map(\.id))
        return sent.filter { known.contains($0) && !wanted.contains($0) }
    }

    /// The part of the video that is sent: the played part, with a little room.
    public static func part(of clip: Clip) -> (start: Double, end: Double) {
        let r = Trim.range(of: clip)
        return (max(0, r.start - 0.3), clip.seconds > 0 ? min(clip.seconds, r.end + 0.3) : r.end)
    }
    /// Names the part, to know when the video has to be sent again.
    public static func partName(of clip: Clip) -> String {
        let p = part(of: clip)
        return String(format: "%.2f-%.2f", p.start, p.end)
    }

    /// The clip as the other person gets it: its times counted from the start of the part that is sent, and without
    /// the opinion, which is his own.
    public static func packed(_ clip: Clip, in data: FormCheckData) -> SharedClip {
        let p = part(of: clip), r = Trim.range(of: clip)
        var c = clip
        c.cloudID = Clip.guestMark + clip.id
        c.trimStart = max(0, r.start - p.start)
        c.trimEnd = max(0, r.end - p.start)
        c.moment = clip.moment.map { max(0, $0 - p.start) }
        c.stills = clip.stills.map { max(0, $0 - p.start) }
        c.seconds = max(0, p.end - p.start)
        c.opinion = ""; c.opinionAt = nil; c.keepUntil = nil
        return SharedClip(clip: c, person: data.persons.first { $0.id == clip.personID }, movement: data.movements.first { $0.id == clip.movementID })
    }

    /// People and movements his own clips use that only came with the other person's clips. They have to be put on his
    /// own list, or his clips would belong to nobody once sharing ends.
    public static func borrowed(by own: FormCheckData, from guests: [SharedClip]) -> (persons: [Person], movements: [Movement]) {
        let people = Set(own.liveClips.map(\.personID)).subtracting(own.persons.map(\.id)), moves = Set(own.liveClips.map(\.movementID)).subtracting(own.movements.map(\.id))
        var p: [String: Person] = [:], m: [String: Movement] = [:]
        for g in guests {
            if let x = g.person, people.contains(x.id) { p[x.id] = x }
            if let x = g.movement, moves.contains(x.id) { m[x.id] = x }
        }
        return (p.values.sorted { $0.id < $1.id }, m.values.sorted { $0.id < $1.id })
    }

    /// The list with the other person's clips in it, for the screens only; it is never written. His own always win.
    public static func joined(_ own: FormCheckData, _ guests: [SharedClip]) -> FormCheckData {
        guard !guests.isEmpty else { return own }
        var out = own
        var clips = Set(own.clips.map(\.id)), people = Set(own.persons.map(\.id)), moves = Set(own.movements.map(\.id))
        for g in guests {
            guard !g.clip.isRemoved, g.clip.isGuest, clips.insert(g.clip.id).inserted else { continue }
            out.clips.append(g.clip)
            if var p = g.person, people.insert(p.id).inserted { p.meta.deletedAt = nil; out.persons.append(p) }
            if var m = g.movement, moves.insert(m.id).inserted { m.meta.deletedAt = nil; out.movements.append(m) }
        }
        return out
    }
}
