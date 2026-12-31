import Foundation

// Invented data for pictures, tests and the `-demo` start. Nobody's real clips.
public extension FormCheckData {
    static func sample(now: Date = Date(), calendar: Calendar = .current) -> FormCheckData {
        var d = Starter.data()
        func ago(_ days: Int, _ hour: Int = 10) -> Date {
            let day = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) ?? now
            return (calendar.date(byAdding: .hour, value: hour, to: day) ?? day).toMillisecond
        }
        func clip(_ id: String, _ person: String, _ move: String, _ sample: String, _ days: Int, star: Bool = false,
                  note: String = "", cue: String = "", detail: String = "", model: Bool = false, marks: [Mark] = []) -> Clip {
            var c = Clip(id: id, personID: person, movementID: move, sample: sample, takenAt: ago(days), seconds: 3, fps: 60, now: ago(days))
            c.star = star; c.note = note; c.cue = cue; c.detail = detail; c.isModel = model; c.marks = marks
            c.moment = 1.8
            return c
        }
        let spine = Mark(id: "m_spine", kind: .line, points: [0.30, 0.94, 0.72, 0.14], colour: 2)
        let knee = Mark(id: "m_knee", kind: .angle, points: [0.50, 0.33, 0.46, 0.55, 0.38, 0.78], colour: 1)
        let head = Mark(id: "m_head", kind: .circle, points: [0.50, 0.22, 0.58, 0.22], colour: 0)
        d.clips = [
            clip("c_d1", "p_1", "mv_driver", "golf-a", 3, star: true, note: "Best contact of the day.", cue: "Head still", detail: "Driver", marks: [spine, knee, head]),
            clip("c_d2", "p_1", "mv_driver", "golf-b", 17, cue: "Slow takeaway", detail: "Driver"),
            clip("c_d3", "p_1", "mv_driver", "golf-b", 40, detail: "Driver"),
            clip("c_d4", "p_1", "mv_driver", "golf-b", 120, detail: "Driver"),
            clip("c_dm", "p_1", "mv_driver", "golf-a", 60, note: "Model swing from the coach.", model: true),
            clip("c_i1", "p_1", "mv_iron", "golf-b", 4, cue: "Weight forward", detail: "7 iron"),
            clip("c_i2", "p_1", "mv_iron", "golf-a", 11, detail: "7 iron"),
            clip("c_f1", "p_1", "mv_freestyle", "swim-a", 9, cue: "Elbow high", detail: "25 m pool"),
            clip("c_f2", "p_1", "mv_freestyle", "swim-a", 30, detail: "25 m pool"),
            clip("c_r1", "p_1", "mv_run_side", "run-a", 12, star: true, cue: "Land under the hip", detail: "5:40 per km"),
            clip("c_r2", "p_1", "mv_run_side", "run-a", 26, detail: "6:00 per km"),
            clip("c_a1", "p_2", "mv_iron", "golf-a", 5, cue: "Finish high", detail: "8 iron"),
        ]
        return d
    }
    /// An invented clip as it comes from the other person's iPhone.
    static func sampleGuests(now: Date = Date()) -> [SharedClip] {
        var c = Clip(id: "c_g1", personID: "p_2", movementID: "mv_driver", cloudID: Clip.guestMark + "c_g1", sample: "golf-b",
                     takenAt: now.addingTimeInterval(-6 * 86_400), seconds: 3, fps: 60, now: now)
        c.moment = 1.8; c.cue = "Turn the hips"; c.detail = "Driver"
        return [SharedClip(clip: c, person: nil, movement: nil)]
    }
}
