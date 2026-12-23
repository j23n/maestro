import Foundation

/// How far the learner is with a text they opened.
public struct OpenedText: Sendable, Hashable {
    public let id: String
    public let openedAt: Date
    /// When it was last read to its end; nil while it is unfinished.
    public let readAt: Date?

    public init(id: String, openedAt: Date, readAt: Date?) {
        self.id = id
        self.openedAt = openedAt
        self.readAt = readAt
    }
}

/// A text Look up offers under "From your texts" (HANDOFF.md 3.3).
public struct RecentText: Sendable, Hashable, Identifiable {
    public let id: String
    /// "reading now", "read on Monday" or "begun last week".
    public let line: String
}

public enum RecentTexts {
    /// The texts opened last, the latest first. The first one still unfinished is the one being read.
    public static func list(_ texts: [OpenedText], limit: Int, now: Date = .now, calendar: Calendar = .current) -> [RecentText] {
        let latest = texts.sorted { ($0.openedAt, $0.id) > ($1.openedAt, $1.id) }.prefix(limit)
        let reading = latest.first { $0.readAt == nil }?.id
        return latest.map { text in
            let line = if let readAt = text.readAt {
                "read \(RelativeDay.phrase(for: readAt, now: now, calendar: calendar))"
            } else if text.id == reading {
                "reading now"
            } else {
                "begun \(RelativeDay.phrase(for: text.openedAt, now: now, calendar: calendar))"
            }
            return RecentText(id: text.id, line: line)
        }
    }
}
