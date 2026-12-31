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
        ChangeEntry(version: "0.1", date: "31 Dec 2026", new: ["The first version."], changed: [], fixed: []),
    ]
    public static var newest: ChangeEntry { entries[0] }
}
