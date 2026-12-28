import Foundation

/// What the learner looks for in Texts, besides the level (HANDOFF.md 3.5).
public struct TextFilter: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        case new = "New", inSeason = "In season", news = "News", conversations = "Conversations", unread = "Not read yet"
    }

    /// A text has to be all of these.
    public var kinds: Set<Kind> = []
    /// One of the texts' topics, such as "food".
    public var topic: String?
    /// Words from a title, an opening, a topic or a collection.
    public var query = ""

    public init(kinds: Set<Kind> = [], topic: String? = nil, query: String = "") {
        self.kinds = kinds
        self.topic = topic
        self.query = query
    }

    public var isEmpty: Bool { kinds.isEmpty && topic == nil && words.isEmpty }

    private var words: [String] { Self.fold(query).split(whereSeparator: \.isWhitespace).map(String.init) }

    /// Without case and accents, so that "perche" finds "perché".
    private static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The texts that fit, unread ones first, else in the order given.
    ///
    /// - Parameters:
    ///   - new: the texts that are new to this device (`PackLibrary.newTexts`).
    ///   - read: the texts read to the end.
    public func apply(to texts: [PackText], new: Set<String>, read: Set<String>, on date: Date = .now,
                      calendar: Calendar = .current) -> [PackText] {
        let words = words
        let found = texts.filter { entry in
            guard topic == nil || entry.text.topics?.contains(topic ?? "") == true else { return false }
            let fits = kinds.allSatisfy { kind in
                switch kind {
                case .new: new.contains(entry.id)
                case .inSeason: !entry.pack.isNews && entry.text.featureWindow?.contains(date, calendar: calendar) == true
                case .news: entry.pack.isNews
                case .conversations: (entry.text.speakers ?? []).count > 1
                case .unread: !read.contains(entry.id)
                }
            }
            guard fits, !words.isEmpty else { return fits }
            let features = (entry.pack.features ?? []).filter { $0.texts.contains(entry.id) }.flatMap { [$0.title, $0.line] }
            let about = Self.fold(([entry.text.title, entry.text.opening ?? "", entry.pack.title] + (entry.text.topics ?? []) + features)
                .joined(separator: "\n"))
            return words.allSatisfy(about.contains)
        }
        return found.filter { !read.contains($0.id) } + found.filter { read.contains($0.id) }
    }
}

extension Sequence where Element == PackText {
    /// The texts' topics with how many texts have each, the most common first.
    public var topicCounts: [(topic: String, count: Int)] {
        let counts = reduce(into: [String: Int]()) { counts, entry in
            for topic in Set(entry.text.topics ?? []) { counts[topic, default: 0] += 1 }
        }
        return counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { (topic: $0.key, count: $0.value) }
    }
}
