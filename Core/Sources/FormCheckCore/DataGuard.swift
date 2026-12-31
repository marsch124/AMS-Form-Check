import Foundation

// The pure rules behind "nothing is ever lost and a removal never comes back". No disk here: the Store calls
// these and they are tested. Removed records keep their tombstone for good: an old device can never bring one back.

public extension FormCheckData {
    /// How many of every kind, for proving a copy or a file.
    struct Counts: Equatable, Sendable {
        public var persons = 0, movements = 0, clips = 0, unreadable = 0
    }
    var counts: Counts {
        Counts(persons: persons.count, movements: movements.count, clips: clips.count,
               unreadable: unreadablePersons.count + unreadableMovements.count + unreadableClips.count)
    }
    /// No record of any kind (removed ones count: they are what carries a removal to the other devices).
    /// A file that holds nothing is never written: it could only ever replace something.
    var holdsNothing: Bool { counts == Counts() }
    var isEmpty: Bool { holdsNothing }
}

public enum DataGuard {
    public struct Restored: Equatable {
        public var data: FormCheckData
        /// Records that exist now but not in the copy: they are removed (with a tombstone), visibly.
        public var removed: Int
        public var broughtBack: Int
    }

    /// Everything as it was in a safety copy, in a form that HOLDS on every device: each restored record is stamped
    /// "now", so it wins over the newer (unwanted) versions the other devices still have; what exists now but not in
    /// the copy is removed with a tombstone, never silently.
    public static func restored(copy: FormCheckData, current: FormCheckData, now: Date = .stamp) -> Restored {
        var out = copy
        var removed = 0, back = 0
        func go<T: Record>(_ path: WritableKeyPath<FormCheckData, [T]>) {
            var list = copy[keyPath: path]
            let inCopy = Set(list.map(\.id))
            let times = Dictionary(current[keyPath: path].map { ($0.id, $0.meta.modifiedAt) }, uniquingKeysWith: max)
            for i in list.indices { list[i].meta.modifiedAt = times[list[i].id].map { now.after($0) } ?? now; if !list[i].isRemoved { back += 1 } }
            for var r in current[keyPath: path] where !inCopy.contains(r.id) {
                if !r.isRemoved { removed += 1; r.meta.deletedAt = now }
                r.meta.modifiedAt = now.after(r.meta.modifiedAt)
                list.append(r)
            }
            out[keyPath: path] = list
        }
        go(\.persons); go(\.movements); go(\.clips)
        let both = FormCheckData.merged(current, copy)
        out.unreadablePersons = both.unreadablePersons
        out.unreadableMovements = both.unreadableMovements
        out.unreadableClips = both.unreadableClips
        out.format = max(copy.format, current.format)
        return Restored(data: out, removed: removed, broughtBack: back)
    }

    /// The proof before a file is written: the bytes decode again and hold the same number of every kind of record
    /// as what is in memory. Nothing that fails this is written.
    public static func bytesHold(_ bytes: Data, _ data: FormCheckData) -> Bool {
        guard let back = try? JSONDecoder.app.decode(FormCheckData.self, from: bytes) else { return false }
        return back.counts == data.counts
    }
}
