import Foundation
import LanguageCore
import Testing
@testable import PackKit

@Suite struct TodayPicksTests {
    let packs = NumberedPacks()

    /// The picks on a day of 2027, or of 2026 for December, for someone who had version 1 of every pack in `known`.
    func picks(_ packs: [MemoryPackSource], _ limit: Int = 3, _ month: Int = 2, _ day: Int = 1, known: [String],
               opened: Set<String> = [], lesson: String? = nil, level: Level = .a1) throws -> [TodayPick] {
        let date = try self.packs.date(month, day)
        let news = PackNews(baseline: Dictionary(uniqueKeysWithValues: known.map { ($0, 1) }))
        return PackLibrary(sources: packs).todayPicks(limit, on: date, news: news, opened: opened, lesson: lesson, level: level,
                                                      calendar: self.packs.calendar)
    }

    func library() throws -> [MemoryPackSource] {
        [try packs.pack("vita", [.init(), .init(), .init(since: 2)], released: ["2026-10-31", "2027-01-20"]),
         try packs.pack("inverno", [.init(window: "easter-75..easter-47"), .init(window: "easter-60..easter-47"), .init(window: "12-01..12-24")]),
         try packs.pack("cronache", [.init(window: "2027-01-20..2027-03-31")], more: #", "kind": "news""#)]
    }

    @Test func eachPickHasAReasonOfItsOwn() throws {
        let known = ["vita", "inverno", "cronache"]
        let four = try picks(try library(), 4, known: known)
        #expect(four.map(\.reason) == [.news, .inSeason, .new, .unopened])
        #expect(four.map(\.id) == ["cronache-1", "inverno-1", "vita-3", "vita-1"])
        #expect(four.map(\.isNew) == [false, false, true, false])
        #expect(four[1].ends == packs.calendar.date(from: DateComponents(year: 2027, month: 2, day: 9)))
        #expect(try picks(try library(), 9, known: known).map(\.id).suffix(2) == ["inverno-2", "vita-2"], "then the next of each")
    }

    @Test func theLessonAndOpenedTextsAreLeftOut() throws {
        let some = try picks(try library(), 9, known: ["vita", "inverno", "cronache"], opened: ["inverno-1", "cronache-1"], lesson: "vita-3")
        #expect(some.map(\.id) == ["inverno-2", "vita-1", "vita-2"])
    }

    @Test func aTextWaitsForItsWindow() throws {
        let easter = try packs.pack("pasqua", [.init(window: "easter-14..easter+1")], released: ["2027-01-20"])
        #expect(try picks([easter], known: []).isEmpty)
        #expect(try picks([easter], 3, 3, 20, known: []).first?.isNew == true)
    }

    @Test func anotherCollectionThenTheNearestLevelComesFirst() throws {
        let library = [try packs.pack("a", [.init(), .init(level: "A2")]), try packs.pack("b", [.init(level: "B1"), .init(level: "B2")])]
        let known = ["a", "b"]
        #expect(try picks(library, known: known, level: .a2).map(\.id) == ["a-2", "b-1", "a-1"], "B2 is out of reach")
        #expect(try picks(library, 1, known: known, lesson: "a-1", level: .a2).map(\.id) == ["b-1"])
    }

    @Test func newTextsAreCountedOneByOne() throws {
        let library = [try packs.pack("vita", [.init(), .init(since: 2), .init(since: 2)], released: ["2026-10-31", "2027-01-20"]),
                       try packs.pack("pasqua", [.init(window: "easter-14..easter+1")], released: ["2027-01-20"])]
        let date = try self.packs.date(2, 1)
        let new = PackLibrary(sources: library).newTexts(on: date, news: PackNews(baseline: ["vita": 1]), opened: ["vita-2"], calendar: packs.calendar)
        #expect(new == ["vita-3"])
    }

    // MARK: Words the learner is forgetting

    /// The IDs and reasons of the picks, for an A2 learner forgetting the words a, b, c and d.
    func refreshed(_ texts: String..., limit: Int = 6, opened: Set<String> = [], lesson: String? = nil) throws -> [String] {
        let json = """
        {"id": "p", "title": "P", "level": "A2", "formatVersion": 2, "version": 1, "language": "it", "translationLanguage": "en",
         "releases": [{"version": 1, "date": "2026-01-01", "note": "R"}], "texts": [\(texts.enumerated().map { $1.replacing("ORDER", with: "\($0 + 1)") }.joined(separator: ","))]}
        """
        let library = PackLibrary(sources: [MemoryPackSource(try #require(PackManifest.decode(Data(json.utf8))))])
        return library.todayPicks(limit, on: try packs.date(2, 1), news: PackNews(baseline: ["p": 1]), opened: opened, lesson: lesson,
                                  level: .a2, fading: ["a", "b", "c", "d"], calendar: packs.calendar)
            .map { "\($0.id) \($0.reason)" }
    }

    func entry(_ id: String, _ lemmas: String, level: String = "A2", window: String? = nil) -> String {
        #"{"id": "\#(id)", "order": ORDER, "title": "T", "level": "\#(level)", "file": "f", "words": 100, "lemmas": {\#(lemmas)}"#
            + (window.map { #", "window": "\#($0)"}"# } ?? "}")
    }

    @Test func textsWithFadingWordsComeFirstAndOnlyOnce() throws {
        let picks = try refreshed(entry("other", #""x": 50"#), entry("some", #""a": 1, "b": 1, "c": 1"#),
                                  entry("most", #""a": 5, "b": 1, "c": 1"#), entry("few", #""a": 9, "b": 9"#))
        #expect(picks == ["most refresh", "some refresh", "other unopened", "few unopened"], "two words aren't enough")
    }

    @Test func atMostTwoTextsAreForFadingWords() throws {
        let words = #""a": 1, "b": 1, "c": 1"#
        let all = [entry("t9", words), entry("t10", words), entry("t11", words)]
        #expect(try refreshed(all[0], all[1], all[2]) == ["t9 refresh", "t10 refresh", "t11 unopened"], "in the library's order")
        #expect(try refreshed(all[0], all[1], all[2], limit: 1) == ["t9 refresh"])
        #expect(try refreshed(all[0], all[1], all[2], opened: ["t9"], lesson: "t10") == ["t11 refresh"])
    }

    @Test func textsForFadingWordsAreInReachAndInSeason() throws {
        let words = #""a": 9, "b": 9, "c": 9"#
        let picks = try refreshed(entry("hard", words, level: "B2"), entry("closed", words, window: "12-01..12-24"),
                                  entry("next", words, level: "B1"))
        #expect(picks == ["next refresh"])
    }
}
