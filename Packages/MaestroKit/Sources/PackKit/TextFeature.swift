import Foundation

/// A moment of the year or a story from the news, while it is on (HANDOFF.md 3.5).
public struct TextFeature: Sendable, Identifiable {
    public let pack: PackManifest
    /// In the target language: the feature's title, or the collection's for texts in none.
    public let title: String
    /// What it's about, in English; nil when the pack says nothing about it.
    public let line: String?
    /// Its texts whose window holds the day, in the library's order. Never empty.
    public let texts: [PackText]
    /// The start of the last day on which one of them is still on.
    public let ends: Date

    /// Its place in the pack's `features`; nil for texts in none.
    public let index: Int?

    public var id: String { "\(pack.id)/\(index.map(String.init) ?? "")" }
}

extension PackLibrary {
    /// What is on, the one that ends soonest first. Among those that end together, the ones with an unread text come
    /// first, then the ones with the most texts.
    public func onNow(_ date: Date = .now, read: Set<String>, calendar: Calendar = .current) -> [TextFeature] {
        let features = packs.flatMap { pack in
            Self.groups(of: entries.filter { $0.pack.id == pack.id }, in: pack).compactMap { group -> TextFeature? in
                let open = group.texts.compactMap { text in
                    text.text.featureWindow?.end(from: date, calendar: calendar).map { (text: text, ends: $0) }
                }
                guard let ends = open.map(\.ends).max() else { return nil }
                return TextFeature(pack: pack, title: group.title, line: group.line, texts: open.map(\.text), ends: ends, index: group.index)
            }
        }
        func rank(_ feature: TextFeature) -> (Date, Int, Int) {
            (feature.ends, feature.texts.contains { !read.contains($0.id) } ? 0 : 1, -feature.texts.count)
        }
        return features.enumerated().sorted { a, b in
            let (x, y) = (rank(a.element), rank(b.element))
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element)
    }

    /// A pack's texts by feature, then those in none under the pack's own title.
    private static func groups(of texts: [PackText], in pack: PackManifest) 
        -> [(index: Int?, title: String, line: String?, texts: [PackText])] {
        var groups: [(index: Int?, title: String, line: String?, texts: [PackText])] = []
        var rest = texts
        for (index, feature) in (pack.features ?? []).enumerated() {
            groups.append((index, feature.title, feature.line, rest.filter { feature.texts.contains($0.id) }))
            rest.removeAll { feature.texts.contains($0.id) }
        }
        groups.append((nil, pack.title, nil, rest))
        return groups
    }
}
