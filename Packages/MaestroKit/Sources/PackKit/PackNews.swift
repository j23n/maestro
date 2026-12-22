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

    /// The first releases, which listed every text of the app at the time, are dated before this day.
    static let firstReleasesEnd = "2026-12-01"

    /// The versions to start from when a device has none saved. For a new learner nothing is new yet.
    /// Someone who used the app before it kept versions has seen the first releases, and only those: a
    /// pack that came later stays out, so all of it is new.
    public static func firstBaseline(for library: PackLibrary, usedBefore: Bool) -> [String: Int] {
        let packs = usedBefore
            ? library.packs.compactMap { pack in
                pack.releases.first { $0.date < firstReleasesEnd }.map { (pack.id, $0.version) }
            }
            : library.packs.map { ($0.id, $0.version) }
        return Dictionary(packs, uniquingKeysWith: { first, _ in first })
    }

    public func isNew(_ entry: PackText, on date: Date, calendar: Calendar = .current) -> Bool {
        guard let since = entry.text.since, since > baseline[entry.pack.id] ?? 0,
              let release = entry.pack.releases.first(where: { $0.version == since }),
              let day = release.day(calendar: calendar),
              let end = calendar.date(byAdding: .day, value: Self.days, to: day) else { return false }
        return date < end
    }
}
