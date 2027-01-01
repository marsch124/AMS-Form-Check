import Foundation

// "How it works" as data, so a test can check it (one short sentence per line, 2–5 lines a part).
// The screens only draw it. The truth is the code: a line describes only what is on a screen in this version.
// Each part has one picture of the real screen, "guide-<id>" in the app's assets (made by Tools/guide-pictures.py).

public enum Guide {
    public static let appVersion = "0.2.1"

    /// One mark or colour with its meaning in a few plain words.
    public struct Sign: Sendable, Equatable, Identifiable {
        public let id: String
        public let symbol: String
        public let hex: String
        public let name: String
        public let meaning: String
        public init(id: String, symbol: String, hex: String, name: String, meaning: String) {
            self.id = id; self.symbol = symbol; self.hex = hex; self.name = name; self.meaning = meaning
        }
    }

    public struct Part: Sendable, Equatable, Identifiable {
        public let id: String
        public let title: String
        /// An SF Symbol.
        public let symbol: String
        public let hex: String
        public let lines: [String]
    }

    /// The colours of the parts (day). The app's Theme uses the same values.
    public enum Hex {
        public static let people = "4B4FBF"
        public static let marks = "C2337F"
        public static let figure = "6B7A12"
        public static let opinion = "8A3FA0"
        public static let together = "80552F"
        public static let storage = "5B6B7F"
        /// Alarms only.
        public static let alarm = "D92D20"
    }

    public static let parts: [Part] = [
        Part(id: "home", title: "Your movements", symbol: "list.bullet", hex: Hex.people, lines: [
            "Pick who is filmed at the top: each person has their own clips.",
            "Every movement sits under its sport: Golf green, Swim blue, Run amber.",
            "Tap a movement to see its clips, newest first.",
            "\"Add a movement\" makes one of your own.",
        ]),
        Part(id: "film", title: "Film and bring in", symbol: "video.fill", hex: Sport.golf.hex, lines: [
            "On iPhone and iPad, Film counts down, films in slow motion and stops by itself.",
            "\"10 in a row\" films ten times by itself; you never touch the iPhone.",
            "Stand inside the dashed outline of last time, and the iPhone stands where it stood then.",
            "A golf swing is cut around the sound of the hit; no sound is kept.",
            "\"Bring in\" takes videos from Photos, or a file from another camera.",
        ]),
        Part(id: "clip", title: "One clip", symbol: "play.rectangle.fill", hex: Sport.swim.hex, lines: [
            "Play at an eighth, a quarter, half or full speed, or step one picture at a time.",
            "Cut sets where the clip starts and ends; the video in Photos is never changed.",
            "Set the key moment, such as impact, so clips can be lined up.",
            "4 stills shows start, top, impact and finish of a golf swing, each beside last time.",
            "Details holds the star, what you were working on, and a note.",
        ]),
        Part(id: "marks", title: "Lines", symbol: "pencil.tip", hex: Hex.marks, lines: [
            "Pick Line, Angle, Circle, Free or Arrow and draw. On iPhone, press Lines first.",
            "An angle shows its degrees.",
            "Rest your finger at the end of a free line and it turns straight.",
            "Tap a line to move or remove it; Hide puts all lines away.",
        ]),
        Part(id: "figure", title: "Stick figure", symbol: "figure.stand", hex: Hex.figure, lines: [
            "Figure draws a stick figure over the body it finds in the picture.",
            "It needs the whole body in view and good light.",
        ]),
        Part(id: "beside", title: "Beside", symbol: "rectangle.split.2x1", hex: Sport.run.hex, lines: [
            "Beside puts a clip next to last time, or next to a model clip.",
            "Pick lists every other clip, with a search on top.",
            "Switch between Side by side and On top.",
            "Both clips run on one clock and meet at the key moment.",
            "Earlier and Later shift the other clip one picture at a time.",
        ]),
        Part(id: "together", title: "See each other's clips", symbol: "person.2.fill", hex: Hex.together, lines: [
            "In Settings, one person invites the other by their Apple email and sends the invitation.",
            "Your clips of the last 3 months, and starred ones, then show on the other iPhone.",
            "Shared clips are for looking and comparing; only the owner can change them.",
            "Videos are sent on Wi-Fi, cut, smaller and without sound; your lines and notes go with them.",
        ]),
        Part(id: "opinion", title: "Opinion", symbol: "text.bubble.fill", hex: Hex.opinion, lines: [
            "Opinion sends up to 8 still pictures of the clip to Claude and shows a short answer.",
            "It happens only when you press the button, with your own key from Settings.",
            "A monthly limit keeps the cost down.",
        ]),
        Part(id: "data", title: "Your clips and data", symbol: "icloud.fill", hex: Hex.storage, lines: [
            "The videos stay in Photos; iCloud Photos brings them to your iPad and Mac.",
            "The list, the notes and the lines are kept in iCloud and on each device.",
            "Clips without a star are offered for removal after 3 months; nothing goes by itself.",
            "A safety copy of the list is made each day you use the app.",
        ]),
    ]

    public static let signs: [Sign] = [
        Sign(id: "golf", symbol: Sport.golf.symbol, hex: Sport.golf.hex, name: "Green", meaning: "Golf."),
        Sign(id: "swim", symbol: Sport.swim.symbol, hex: Sport.swim.hex, name: "Blue", meaning: "Swimming."),
        Sign(id: "run", symbol: Sport.run.symbol, hex: Sport.run.hex, name: "Amber", meaning: "Running."),
        Sign(id: "other", symbol: Sport.other.symbol, hex: Sport.other.hex, name: "Purple", meaning: "A movement of your own."),
        Sign(id: "person", symbol: "person.fill", hex: Hex.people, name: "Indigo person", meaning: "Whose clips are shown."),
        Sign(id: "star", symbol: "star.fill", hex: "C99A06", name: "Yellow star", meaning: "A good clip: kept, never offered for removal."),
        Sign(id: "model", symbol: "person.crop.rectangle.badge.plus", hex: Sport.golf.hex, name: "\"Model\"", meaning: "A professional's or coach's clip, to compare with."),
        Sign(id: "moment", symbol: "flag.fill", hex: Sport.swim.hex, name: "Flag", meaning: "The key moment (impact, foot strike, hand entry) clips are lined up at."),
        Sign(id: "cut", symbol: "scissors", hex: Sport.swim.hex, name: "Scissors", meaning: "Cut: where the clip starts and ends."),
        Sign(id: "marks", symbol: "pencil.tip", hex: Hex.marks, name: "Pink pen", meaning: "Lines you draw on a clip."),
        Sign(id: "hide", symbol: "eye.slash", hex: Hex.marks, name: "Eye with a line", meaning: "The lines are hidden, not removed."),
        Sign(id: "figure", symbol: "figure.stand", hex: Hex.figure, name: "Olive figure", meaning: "The stick figure is drawn over the body."),
        Sign(id: "beside", symbol: "rectangle.split.2x1", hex: Sport.run.hex, name: "Two boxes", meaning: "Two clips beside each other."),
        Sign(id: "row", symbol: "repeat", hex: Sport.golf.hex, name: "Two turning arrows", meaning: "Films ten times in a row."),
        Sign(id: "outline", symbol: "person.and.background.dotted", hex: Sport.golf.hex, name: "Dashed person", meaning: "The outline of last time in the camera."),
        Sign(id: "stills", symbol: "square.grid.2x2", hex: Sport.golf.hex, name: "Four boxes", meaning: "The four stills of a golf swing."),
        Sign(id: "shared", symbol: "person.2.fill", hex: Hex.together, name: "Two brown people", meaning: "Clips two people share; \"Shared\" on a clip means it is the other person's."),
        Sign(id: "opinion", symbol: "text.bubble.fill", hex: Hex.opinion, name: "Plum speech bubble", meaning: "An opinion from Claude; sends pictures only when pressed."),
        Sign(id: "old", symbol: "clock.arrow.circlepath", hex: Hex.storage, name: "Clock with an arrow", meaning: "Clips older than 3 months without a star."),
        Sign(id: "cloud", symbol: "icloud.fill", hex: Hex.storage, name: "Grey cloud", meaning: "A line about iCloud and saving."),
        Sign(id: "alarm", symbol: "exclamationmark.triangle.fill", hex: Hex.alarm, name: "Red triangle", meaning: "Something could not be saved, read or found, or is not allowed."),
    ]
}
