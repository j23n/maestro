import LanguageCore
import LexiconKit

/// Search over the Reference tab's grammar topics and useful phrases (HANDOFF.md 3.3), in either language
/// and ignoring case and accents. Verb forms go through the dictionary's `Lookup`.
public enum ReferenceSearch {
    /// Topics whose title, summary or ID has the query, titles first.
    public static func topics(_ query: String, in topics: [GrammarTopicRow]) -> [GrammarTopicRow] {
        ranked(topics, query: query) { [$0.title, $0.id.replacing("-", with: " "), $0.summary] }
    }

    /// Functions whose name, label, phrases or their English have the query, names first.
    public static func functions(_ query: String, in functions: [PhraseFunction]) -> [PhraseFunction] {
        ranked(functions, query: query) { f in
            [f.name, f.label] + f.phrases.flatMap { [$0.text, $0.english] }
        }
    }

    /// The items with a field that has the query at the start of a word, in the order of the first field
    /// that does. Past three letters it may also start inside a word.
    private static func ranked<T>(_ items: [T], query: String, fields: (T) -> [String]) -> [T] {
        let needle = Normalizer.fold(Normalizer.query(query))
        guard needle.count > 1 else { return [] }
        let hits = items.enumerated().compactMap { offset, item -> (rank: Int, offset: Int, item: T)? in
            let folded = fields(item).map { " " + Normalizer.fold($0) }
            if let rank = folded.firstIndex(where: { startsWord(needle, in: $0) }) { return (rank, offset, item) }
            if needle.count > 3, folded.contains(where: { $0.contains(needle) }) { return (folded.count, offset, item) }
            return nil
        }
        return hits.sorted { ($0.rank, $0.offset) < ($1.rank, $1.offset) }.map(\.item)
    }

    private static func startsWord(_ needle: String, in text: String) -> Bool {
        text.ranges(of: needle).contains { !text[text.index(before: $0.lowerBound)].isLetter }
    }
}
