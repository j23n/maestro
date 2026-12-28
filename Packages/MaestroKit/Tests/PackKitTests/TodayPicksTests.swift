import Foundation
import LanguageCore
import Testing
@testable import PackKit

@Suite struct TodayPicksTests {
    let cards = TodayCardTests()

    /// The picks on a day of 2027, or of 2026 for December, for someone who had version 1 of every pack in `known`.
    func picks(_ packs: [MemoryPackSource], _ limit: Int = 3, _ month: Int = 2, _ day: Int = 1, known: [String],
               opened: Set<String> = [], lesson: String? = nil, level: Level = .a1) throws -> [TodayPick] {
        let components = DateComponents(year: month == 12 ? 2026 : 2027, month: month, day: day, hour: 12)
        let date = try #require(cards.calendar.date(from: components))
        let news = PackNews(baseline: Dictionary(uniqueKeysWithValues: known.map { ($0, 1) }))
        return PackLibrary(sources: packs).todayPicks(limit, on: date, news: news, opened: opened, lesson: lesson, level: level,
                                                      calendar: cards.calendar)
    }

    func library() throws -> [MemoryPackSource] {
        [try cards.pack("vita", [.init(), .init(), .init(since: 2)], released: ["2026-10-31", "2027-01-20"]),
         try cards.pack("inverno", [.init(window: "easter-75..easter-47"), .init(window: "easter-60..easter-47"), .init(window: "12-01..12-24")]),
         try cards.pack("cronache", [.init(window: "2027-01-20..2027-03-31")], more: #", "kind": "news""#)]
    }

    @Test func eachPickHasAReasonOfItsOwn() throws {
        let known = ["vita", "inverno", "cronache"]
        let four = try picks(try library(), 4, known: known)
        #expect(four.map(\.reason) == [.news, .inSeason, .new, .unopened])
        #expect(four.map(\.id) == ["cronache-1", "inverno-1", "vita-3", "vita-1"])
        #expect(four.map(\.isNew) == [false, false, true, false])
        #expect(four[1].ends == cards.calendar.date(from: DateComponents(year: 2027, month: 2, day: 9)))
        #expect(try picks(try library(), 9, known: known).map(\.id).suffix(2) == ["inverno-2", "vita-2"], "then the next of each")
    }

    @Test func theLessonAndOpenedTextsAreLeftOut() throws {
        let some = try picks(try library(), 9, known: ["vita", "inverno", "cronache"], opened: ["inverno-1", "cronache-1"], lesson: "vita-3")
        #expect(some.map(\.id) == ["inverno-2", "vita-1", "vita-2"])
    }

    @Test func aTextWaitsForItsWindow() throws {
        let easter = try cards.pack("pasqua", [.init(window: "easter-14..easter+1")], released: ["2027-01-20"])
        #expect(try picks([easter], known: []).isEmpty)
        #expect(try picks([easter], 3, 3, 20, known: []).first?.isNew == true)
    }

    @Test func anotherCollectionThenTheNearestLevelComesFirst() throws {
        let packs = [try cards.pack("a", [.init(), .init(level: "A2")]), try cards.pack("b", [.init(level: "B1"), .init(level: "B2")])]
        let known = ["a", "b"]
        #expect(try picks(packs, known: known, level: .a2).map(\.id) == ["a-2", "b-1", "a-1"], "B2 is out of reach")
        #expect(try picks(packs, 1, known: known, lesson: "a-1", level: .a2).map(\.id) == ["b-1"])
    }

    @Test func newTextsAreCountedOneByOne() throws {
        let packs = [try cards.pack("vita", [.init(), .init(since: 2), .init(since: 2)], released: ["2026-10-31", "2027-01-20"]),
                     try cards.pack("pasqua", [.init(window: "easter-14..easter+1")], released: ["2027-01-20"])]
        let date = try #require(cards.calendar.date(from: DateComponents(year: 2027, month: 2, day: 1)))
        let new = PackLibrary(sources: packs).newTexts(on: date, news: PackNews(baseline: ["vita": 1]), opened: ["vita-2"], calendar: cards.calendar)
        #expect(new == ["vita-3"])
    }
}
