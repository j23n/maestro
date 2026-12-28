import Foundation
import LanguageCore
import Testing
@testable import PackKit

/// Packs made up for a test, and days to look at them.
struct NumberedPacks {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        return c
    }()

    struct Text {
        var level = "A1"
        var window: String?
        var since = 1
    }

    /// A pack with its texts numbered from 1 and its releases dated in order.
    func pack(_ id: String, _ texts: [Text], released: [String] = ["2026-10-31"], more: String = "") throws -> MemoryPackSource {
        let entries = texts.enumerated().map { n, text in
            """
            {"id": "\(id)-\(n + 1)", "order": \(n + 1), "title": "T", "level": "\(text.level)", "file": "f", "words": 10,
             "since": \(text.since)\(text.window.map { #", "window": "\#($0)""# } ?? "")}
            """
        }
        let releases = released.enumerated().reversed().map {
            #"{"version": \#($0 + 1), "date": "\#($1)", "note": "Release \#($0 + 1)"}"#
        }
        let json = """
        {"id": "\(id)", "title": "Pack \(id)", "level": "A1", "formatVersion": 2, "version": \(released.count), "language": "it",
         "translationLanguage": "en", "releases": [\(releases.joined(separator: ","))],
         "texts": [\(entries.joined(separator: ","))]\(more)}
        """
        return MemoryPackSource(try #require(PackManifest.decode(Data(json.utf8))))
    }

    func feature(_ title: String, _ texts: [String]) -> String {
        #", "features": [{"title": "\#(title)", "line": "About it", "texts": [\#(texts.map { "\"\($0)\"" }.joined(separator: ","))]}]"#
    }

    /// A day of 2027, or of 2026 for December.
    func date(_ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: month == 12 ? 2026 : 2027, month: month, day: day, hour: 12)))
    }
}
