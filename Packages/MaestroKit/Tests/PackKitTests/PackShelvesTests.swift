import Foundation
import Testing
@testable import PackKit

@Suite struct PackShelvesTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        return c
    }()

    /// A pack whose texts have these windows, nil for none.
    func pack(_ id: String, _ windows: [String?]) throws -> MemoryPackSource {
        let texts = windows.enumerated().map { n, window in
            """
            {"id": "\(id)-\(n + 1)", "order": \(n + 1), "title": "T", "level": "A1", "file": "f", "words": 10\
            \(window.map { #", "window": "\#($0)""# } ?? "")}
            """
        }
        let json = """
        {"id": "\(id)", "title": "\(id)", "level": "A1", "formatVersion": 2, "version": 1, "language": "it",
         "translationLanguage": "en", "releases": [], "texts": [\(texts.joined(separator: ","))]}
        """
        return MemoryPackSource(try #require(PackManifest.decode(Data(json.utf8))))
    }

    func library() throws -> PackLibrary {
        PackLibrary(sources: [try pack("a", [nil, nil]), try pack("inverno", [nil, "12-01..02-28"]),
                              try pack("natale", ["12-01..01-06", "12-01..12-26", nil]), try pack("z", [nil])])
    }

    func shelves(_ month: Int, _ day: Int, read: Set<String> = []) throws -> [PackShelf] {
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)))
        return try library().shelves(on: date, read: read, calendar: calendar)
    }

    @Test func outOfSeasonTheOrderIsTheLibrarys() throws {
        let june = try shelves(6, 20)
        #expect(june.map(\.id) == ["a", "inverno", "natale", "z"])
        #expect(june.allSatisfy { !$0.isInSeason })
        #expect(june[1].texts.map(\.id) == ["inverno-1", "inverno-2"])
    }

    @Test func theCollectionEndingSoonestComesFirst() throws {
        let december = try shelves(12, 20)
        #expect(december.map(\.id) == ["natale", "inverno", "a", "z"])
        #expect(december.map(\.isInSeason) == [true, true, false, false])
    }

    @Test func unreadTextsInSeasonLeadTheirRow() throws {
        #expect(try shelves(12, 20)[1].texts.map(\.id) == ["inverno-2", "inverno-1"])
        #expect(try shelves(12, 20, read: ["inverno-2"])[1].texts.map(\.id) == ["inverno-1", "inverno-2"])
        #expect(try shelves(12, 28)[0].texts.map(\.id) == ["natale-1", "natale-2", "natale-3"])
    }
}
