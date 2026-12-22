import Foundation
import LanguageCore
import Testing
@testable import PackKit

@Suite struct TodayCardTests {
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

    /// The card on a day of 2027, or of 2026 for December, for someone who had version 1 of every pack in `known`.
    func card(_ packs: [MemoryPackSource], _ month: Int, _ day: Int, known: [String] = [], opened: Set<String> = [],
              lesson: String? = nil, level: Level = .a1) throws -> TodayCard? {
        let components = DateComponents(year: month == 12 ? 2026 : 2027, month: month, day: day, hour: 12)
        let date = try #require(calendar.date(from: components))
        let news = PackNews(baseline: Dictionary(uniqueKeysWithValues: known.map { ($0, 1) }))
        return PackLibrary(sources: packs).todayCard(on: date, news: news, opened: opened, lesson: lesson, level: level, calendar: calendar)
    }

    @Test func aMomentOfTheYearHasItsOwnNameAndTexts() throws {
        let winter = try pack("inverno", [Text(window: "12-01..12-24"), Text(window: "easter-75..easter-47"), Text(window: "easter-60..easter-47")],
                              more: feature("Carnevale", ["inverno-2", "inverno-3"]))
        let february = try #require(try card([winter], 2, 1, known: ["inverno"]))
        #expect(february.reason == .inSeason && february.title == "Carnevale" && february.line == "About it")
        #expect(february.texts.map(\.id) == ["inverno-2", "inverno-3"])
        #expect(february.ends == calendar.date(from: DateComponents(year: 2027, month: 2, day: 9)))
        let january = try #require(try card([winter], 1, 15, known: ["inverno"]))
        #expect(january.texts.map(\.id) == ["inverno-2"], "only the texts whose time it is")
        let december = try #require(try card([winter], 12, 10, known: ["inverno"]))
        #expect(december.title == "Pack inverno" && december.line == nil, "a text in no feature goes by its pack")
        #expect(try card([winter], 6, 1, known: ["inverno"]) == nil)
    }

    @Test func aNewPackInSeasonComesBeforeAnOldOneThatClosesTheSameDay() throws {
        let old = try pack("inverno", [Text(window: "12-01..12-24")])
        let new = try pack("natale", [Text(window: "12-01..12-24"), Text(window: "12-01..01-06")], released: ["2026-12-22"])
        let december = try #require(try card([old, new], 12, 22, known: ["inverno"]))
        #expect(december.pack.id == "natale" && december.reason == .new)
        #expect(december.texts.count == 2)
    }

    @Test func whatClosesFirstComesFirst() throws {
        let news = try pack("cronache", [Text(window: "2027-01-20..2027-03-31")], more: #", "kind": "news""#)
        let carnival = try pack("inverno", [Text(window: "easter-60..easter-47")])
        let known = ["cronache", "inverno"]
        #expect(try card([news, carnival], 2, 1, known: known)?.reason == .inSeason)
        let march = try #require(try card([news, carnival], 3, 9, known: known))
        #expect(march.reason == .news && march.pack.id == "cronache")
        #expect(try card([news, carnival], 4, 1, known: known) == nil, "a story from the news doesn't come back")
    }

    @Test func aNewTextWaitsForItsWindow() throws {
        let easter = try pack("pasqua", [Text(window: "easter-14..easter+1")], released: ["2027-02-01"])
        #expect(try card([easter], 2, 10) == nil)
        #expect(try card([easter], 3, 20)?.reason == .new)
    }

    @Test func newTextsWithoutDatesComeAfterTheOnesWithThem() throws {
        let stories = try pack("racconti", [Text(), Text(since: 2), Text(since: 3)], released: ["2026-10-31", "2027-01-10", "2027-01-25"])
        let other = try pack("vita", [Text(), Text(since: 2)], released: ["2026-10-31", "2027-01-30"])
        let carnival = try pack("inverno", [Text(window: "easter-60..easter-47")])
        let known = ["racconti", "vita", "inverno"]
        #expect(try card([stories, other, carnival], 2, 1, known: known)?.pack.id == "inverno")
        #expect(try card([stories, other, carnival], 2, 20, known: known)?.pack.id == "vita", "the newest release first")
        let after = try #require(try card([stories, other, carnival], 2, 20, known: known, opened: ["vita-2"]))
        #expect(after.pack.id == "racconti" && after.reason == .new && after.line == "Release 3")
        #expect(after.texts.map(\.id) == ["racconti-2", "racconti-3"])
    }

    @Test func openedTextsLeaveTheCard() throws {
        let carnival = try pack("inverno", [Text(window: "easter-75..easter-47"), Text(window: "easter-60..easter-47")])
        #expect(try card([carnival], 2, 1, known: ["inverno"], opened: ["inverno-1"])?.texts.map(\.id) == ["inverno-2"])
        #expect(try card([carnival], 2, 1, known: ["inverno"], opened: ["inverno-1", "inverno-2"]) == nil)
    }

    @Test func theNextLessonAloneIsNoCard() throws {
        let carnival = try pack("inverno", [Text(window: "easter-75..easter-47"), Text(window: "easter-60..easter-47")])
        #expect(try card([carnival], 2, 1, known: ["inverno"], opened: ["inverno-1"], lesson: "inverno-2") == nil)
        #expect(try card([carnival], 2, 1, known: ["inverno"], lesson: "inverno-2")?.texts.count == 2)
    }

    @Test func aCardNeedsATextWithinReach() throws {
        let hard = try pack("inverno", [Text(level: "B1", window: "easter-75..easter-47"), Text(level: "B2", window: "easter-75..easter-47")])
        #expect(try card([hard], 2, 1, known: ["inverno"], level: .a1) == nil)
        #expect(try card([hard], 2, 1, known: ["inverno"], level: .a2)?.texts.count == 2)
        #expect(try card([hard], 2, 1, known: ["inverno"], level: .b2) != nil, "easier texts are always within reach")
    }

    @Test func onlyTextsWithinReachRankACard() throws {
        let hard = try pack("inverno", [Text(window: "12-26..01-05"), Text(level: "B1", window: "12-15..12-26")])
        let easy = try pack("natale", [Text(level: "A2", window: "12-01..12-28")])
        let known = ["inverno", "natale"]
        #expect(try card([hard, easy], 12, 26, known: known, level: .a1)?.pack.id == "natale", "inverno's B1 text closes today")
        let inverno = try #require(try card([hard, easy], 12, 26, known: known, level: .b1))
        #expect(inverno.pack.id == "inverno" && inverno.texts.count == 2)
    }

    @Test func theNearestUnopenedCollectionComesFirst() throws {
        let packs = [try pack("primi", [Text()]), try pack("racconti", [Text(level: "B1")]), try pack("vita", [Text(level: "A2")])]
        let known = ["primi", "racconti", "vita"]
        #expect(try card(packs, 6, 1, known: known, level: .b2)?.pack.id == "racconti", "the nearest below")
        #expect(try card(packs, 6, 1, known: known, opened: ["vita-1"], level: .a2)?.pack.id == "racconti", "one above before one below")
    }

    @Test func withNothingDatedOrNewItSuggestsAnUnopenedCollection() throws {
        let packs = [try pack("primi", [Text()]), try pack("racconti", [Text(level: "A2"), Text(level: "B1")]),
                     try pack("natale", [Text(window: "12-01..01-06")])]
        let known = ["primi", "racconti", "natale"]
        let june = try #require(try card(packs, 6, 1, known: known, level: .a2))
        #expect(june.reason == .unopened && june.pack.id == "racconti", "one with a text at the learner's level first")
        #expect(try card(packs, 6, 1, known: known, opened: ["racconti-1"], level: .a2)?.pack.id == "primi")
        #expect(try card(packs, 6, 1, known: known, opened: ["racconti-1", "primi-1"], level: .a2) == nil)
    }
}
