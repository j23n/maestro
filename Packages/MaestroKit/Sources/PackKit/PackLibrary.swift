import Foundation
import LanguageCore

public enum PackError: Error, CustomStringConvertible {
    case missingText(String)

    public var description: String {
        switch self {
        case .missingText(let id): "Text \(id) isn't in any pack this app can read"
        }
    }
}

/// Somewhere the app gets packs from (HANDOFF.md 6.3): the app's bundle today, downloads later.
public protocol PackSource: Sendable {
    /// The manifests of the packs it has now, leaving out those this app can't read.
    func manifests() -> [PackManifest]
    /// A file of one of its packs, by its path in the pack, such as `texts/inverno-01.json`.
    func contents(of file: String, inPack packID: String) throws -> Data
}

/// Packs in a folder on disk, one folder each: manifest.json plus texts/<id>.json.
public struct FolderPackSource: PackSource {
    private let packs: [String: (manifest: PackManifest, folder: URL)]

    public init(directory: URL) {
        let children = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var found: [String: (manifest: PackManifest, folder: URL)] = [:]
        for child in children {
            guard let data = try? Data(contentsOf: child.appendingPathComponent("manifest.json")),
                  let manifest = PackManifest.decode(data) else { continue }
            found[manifest.id] = (manifest, child)
        }
        packs = found
    }

    public func manifests() -> [PackManifest] {
        packs.values.map(\.manifest).sorted { $0.id < $1.id }
    }

    public func contents(of file: String, inPack packID: String) throws -> Data {
        guard let pack = packs[packID] else { throw PackError.missingText(file) }
        return try Data(contentsOf: pack.folder.appendingPathComponent(file))
    }
}

/// A text of the library, with the pack copy it is read from.
public struct PackText: Sendable, Identifiable {
    public let pack: PackManifest
    public let text: PackManifest.TextEntry
    let source: any PackSource

    public var id: String { text.id }
    public var level: String { text.level ?? pack.level }
}

/// Every text the app can show, from all its pack sources. For each pack:
///
/// - The highest version wins, wherever it came from; on a tie, the earlier source.
/// - A text of it that this app can't read comes from the next lower version that has a readable copy.
///   Without one it is in `needsUpdate`.
/// - A text the highest version no longer has is gone, even if a lower version still holds it.
public struct PackLibrary: Sendable {
    /// The newest text file format this app reads. A text that needs a newer one says so in its manifest.
    public static let supportedTextFormat = 1

    /// The winning copy of each pack, by ID.
    public let packs: [PackManifest]
    /// The readable texts, ordered by level, then pack, then order.
    public let entries: [PackText]
    /// Texts of the winning packs that only a newer app can read, in the same order.
    public let needsUpdate: [PackText]
    private let byID: [String: PackText]

    /// - Parameter topics: the grammar topics the app has pages for. A text that introduces another one
    ///   waits for the app version that has it. Nil skips the check.
    public init(sources: [any PackSource], topics: Set<String>? = nil) {
        var copies: [String: [(manifest: PackManifest, source: any PackSource)]] = [:]
        for source in sources {
            for manifest in source.manifests() { copies[manifest.id, default: []].append((manifest, source)) }
        }
        var winners: [PackManifest] = []
        var readable: [PackText] = []
        var tooNew: [PackText] = []
        for id in copies.keys.sorted() {
            let ranked = (copies[id] ?? []).enumerated()
                .sorted { ($1.element.manifest.version, $0.offset) < ($0.element.manifest.version, $1.offset) }
                .map(\.element)
            guard let newest = ranked.first else { continue }
            winners.append(newest.manifest)
            for text in newest.manifest.texts {
                let copy = ranked.lazy.compactMap { copy -> PackText? in
                    guard let entry = copy.manifest.texts.first(where: { $0.id == text.id }),
                          Self.canRead(entry, topics: topics) else { return nil }
                    return PackText(pack: copy.manifest, text: entry, source: copy.source)
                }.first
                if let copy {
                    readable.append(copy)
                } else {
                    tooNew.append(PackText(pack: newest.manifest, text: text, source: newest.source))
                }
            }
        }
        packs = winners
        entries = readable.sorted(by: Self.inOrder)
        needsUpdate = tooNew.sorted(by: Self.inOrder)
        byID = Dictionary(readable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func canRead(_ text: PackManifest.TextEntry, topics: Set<String>?) -> Bool {
        guard (text.format ?? 1) <= supportedTextFormat else { return false }
        guard let topics else { return true }
        return topics.isSuperset(of: text.grammar?.introduces ?? [])
    }

    private static func inOrder(_ a: PackText, _ b: PackText) -> Bool {
        let la = Level(rawValue: a.level) ?? .b2, lb = Level(rawValue: b.level) ?? .b2
        if la != lb { return la < lb }
        if a.pack.id != b.pack.id { return a.pack.id < b.pack.id }
        return a.text.order < b.text.order
    }

    /// Texts whose feature window holds the date, such as the winter texts in December.
    public func featured(on date: Date, calendar: Calendar = .current) -> [PackText] {
        entries.filter { $0.text.featureWindow?.contains(date, calendar: calendar) ?? false }
    }

    public func entry(for textID: String) -> PackText? { byID[textID] }

    public func load(_ textID: String) throws -> ReadingText {
        guard let found = byID[textID] else { throw PackError.missingText(textID) }
        let data = try found.source.contents(of: found.text.file, inPack: found.pack.id)
        return try JSONDecoder().decode(ReadingText.self, from: data)
    }

    /// Lemma -> count of running words for every text, for Known %.
    public var lemmaCounts: [String: [String: Int]] {
        byID.compactMapValues(\.text.lemmas)
    }

    /// IDs of the texts that use a lemma, most uses first.
    public func texts(using lemmaID: String) -> [String] {
        entries.compactMap { entry in entry.text.lemmas?[lemmaID].map { (id: entry.id, count: $0) } }
            .sorted { ($1.count, $0.id) < ($0.count, $1.id) }
            .map(\.id)
    }
}
