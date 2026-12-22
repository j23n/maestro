import Foundation

/// A collection as Texts shows it (HANDOFF.md 3.5).
public struct PackShelf: Sendable, Identifiable {
    public let pack: PackManifest
    public let texts: [PackText]
    /// Whether the feature window of any of its texts holds the day.
    public let isInSeason: Bool

    public var id: String { pack.id }
}

extension PackLibrary {
    /// Every text once, in its collection's row. The collections in season come first, the one whose window
    /// ends soonest before the others, and their unread texts in season come first in the row.
    public func shelves(on date: Date = .now, read: Set<String>, calendar: Calendar = .current) -> [PackShelf] {
        var order: [String] = []
        var byPack: [String: [PackText]] = [:]
        for entry in entries {
            if byPack[entry.pack.id] == nil { order.append(entry.pack.id) }
            byPack[entry.pack.id, default: []].append(entry)
        }
        let shelves = order.enumerated().compactMap { offset, id -> (shelf: PackShelf, end: Date, offset: Int)? in
            guard let texts = byPack[id], let pack = texts.first?.pack else { return nil }
            let ends = texts.compactMap { $0.text.featureWindow?.end(from: date, calendar: calendar) }
            let first = texts.filter {
                !read.contains($0.id) && $0.text.featureWindow?.contains(date, calendar: calendar) == true
            }
            let firstIDs = Set(first.map(\.id))
            let shelf = PackShelf(pack: pack, texts: first + texts.filter { !firstIDs.contains($0.id) }, isInSeason: !ends.isEmpty)
            return (shelf, ends.min() ?? .distantFuture, offset)
        }
        return shelves.sorted { ($0.end, $0.offset) < ($1.end, $1.offset) }.map(\.shelf)
    }
}
