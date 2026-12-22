import Foundation

/// Which texts are new to this device (HANDOFF.md 3.5): the ones released after the pack versions it
/// started with, until the learner opens them or their release is two months old.
public struct PackNews: Sendable {
    /// How long a release counts as new.
    public static let days = 60

    /// Pack ID -> the version the learner started with. A pack that isn't here is new as a whole.
    public let baseline: [String: Int]

    public init(baseline: [String: Int]) {
        self.baseline = baseline
    }

    /// The versions to start from when a device has none saved. Someone who used the app before versions
    /// existed has seen each pack's first release; for anyone else, nothing is new yet.
    public static func firstBaseline(for library: PackLibrary, usedBefore: Bool) -> [String: Int] {
        Dictionary(library.packs.map { ($0.id, usedBefore ? min($0.version, 1) : $0.version) },
                   uniquingKeysWith: { first, _ in first })
    }

    public func isNew(_ entry: PackText, on date: Date, calendar: Calendar = .current) -> Bool {
        guard let since = entry.text.since, since > baseline[entry.pack.id] ?? 0,
              let release = entry.pack.releases.first(where: { $0.version == since }),
              let day = release.day(calendar: calendar),
              let end = calendar.date(byAdding: .day, value: Self.days, to: day) else { return false }
        return date < end
    }
}
