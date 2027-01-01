import Foundation

// "What's new": every version, newest first. All words are plain English.

public struct ChangeEntry: Sendable, Equatable, Identifiable {
    public let version: String
    public let date: String
    public let new: [String]
    public let changed: [String]
    public let fixed: [String]
    public var id: String { version }
}

public enum ChangeLog {
    public static let entries: [ChangeEntry] = [
        ChangeEntry(version: "0.2.1", date: "1 Jan 2027", new: [
            "Pick, beside a clip: the other clips now stand in a list with a search on top, ready to type in. Type a date as it is written, such as 15 Dec, or the club or a name. Before: one long menu to scroll.",
            "Film, on the first page, and Movement in a clip's details open the same kind of list with a search.",
        ], changed: [], fixed: []),
        ChangeEntry(version: "0.2", date: "31 Dec 2026", new: [
            "10 in a row: Form Check films ten times by itself. After each take it saves, and 10, 15, 20 or 30 seconds later (Settings; the countdown is part of it) it films the next. You never touch the iPhone; Stop ends the row and keeps what is there.",
            "Golf swings are cut by themselves around the sound of the hit: 2.5 seconds before it, 1.7 after it, and the hit is set as the impact. The microphone is only used to find the hit; no sound is kept. When no hit is heard the clip stays whole and the page says so. You can switch it off in Settings.",
            "The outline of last time: a dashed line in the camera shows where the body stood at the start of your last clip, so the iPhone can stand in the same place again. It goes while filming, and you can hide it.",
            "4 stills: start, top, impact and finish of a golf swing, each beside the same moment of last time. Form Check finds them from the way of the hands; tap a picture and press Earlier or Later to move it.",
            "See each other's clips (Settings): two people, each on their own iPhone, see each other's clips and can put them beside their own. One invites the other by Apple email. Looking only; videos are sent on Wi-Fi, cut, made smaller and without sound; your lines, words and notes on a clip go with it. Clips from the other person say \"Shared\".",
            "Beside: Pick now also offers the other people's clips of the same movement.",
        ], changed: [
            "Film has three ways to start, with a symbol over each word: Countdown, 10 in a row, I press.",
            "\"Set impact here\" is now called \"Set impact\"; it still means the picture on show.",
        ], fixed: []),
        ChangeEntry(version: "0.1", date: "31 Dec 2026", new: [
            "The first version, for iPhone, iPad and Mac.",
            "Movements: Golf (Driver, Iron, Wedge, Putt), Swim (Freestyle) and Run (from the side, from behind) are there from the start, each sport in its own colour. You can add movements of your own.",
            "People: Martin and Anna each have their own clips; a switch at the top picks who is shown. Names can be changed and people added in Settings.",
            "Film (iPhone and iPad): a countdown (3, 5 or 10 seconds), then it films 5, 8, 12 or 20 seconds in slow motion (240 or 120 pictures a second) and stops by itself, with tones you can hear from a distance. \"I press\" starts and stops by hand.",
            "Bring in: videos that are already in Photos, or a file from an action camera or from someone else.",
            "The videos stay in Photos. Form Check keeps only a small list in iCloud: which video, the cut, the lines and the notes.",
            "One clip: play at an eighth, a quarter, half or full speed, step one picture at a time, and drag along the bar.",
            "Cut: set where a clip starts and ends. The video in Photos is never changed.",
            "Lines: line, angle with its degrees, circle, freehand and arrow, in six colours. They are kept with the clip and can be hidden. Rest your finger at the end of a freehand line and it turns straight.",
            "Stick figure: drawn over the body the app finds in the picture.",
            "Beside: a clip next to last time or next to a model clip, side by side or one on top of the other. Both run on one clock and meet at the key moment (impact, foot strike, hand entry); Earlier and Later shift one clip a picture at a time.",
            "Model clips: bring in a professional's or coach's clip for a movement and put it beside your own.",
            "If a film cannot be saved into Photos, or the app is closed too early, it is kept and offered again the next time you open Film.",
            "With each clip: a star, what you were working on, club or pace or place, and a note.",
            "Opinion: Claude looks at up to 8 still pictures of a clip and answers in a few lines. Only when you press the button, with your own key, with a monthly limit of 2, 5 or 10 dollars.",
            "Clips without a star that are older than 3 months are offered for removal. Nothing goes unless you press Remove, and Photos asks once more.",
            "Settings has How it works, with Signs in this app, and What's new. A safety copy of the list is made each day you use the app.",
        ], changed: [], fixed: []),
    ]
    public static var newest: ChangeEntry { entries[0] }
}
