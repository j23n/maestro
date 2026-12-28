import Foundation
import LanguageCore
import Testing
@testable import PackKit

@Suite struct TextFeatureTests {
    let packs = NumberedPacks()

    func onNow(_ sources: [MemoryPackSource], _ month: Int, _ day: Int, read: Set<String> = []) throws -> [TextFeature] {
        PackLibrary(sources: sources).onNow(try packs.date(month, day), read: read, calendar: packs.calendar)
    }

    @Test func aMomentOfTheYearHasItsOwnNameAndTexts() throws {
        let winter = try packs.pack("inverno", [.init(window: "12-01..12-24"), .init(window: "easter-75..easter-47"), .init(window: "easter-60..easter-50")],
                                    more: packs.feature("Carnevale", ["inverno-2", "inverno-3"]))
        let february = try #require(try onNow([winter], 2, 1).first)
        #expect(february.title == "Carnevale" && february.line == "About it")
        #expect(february.texts.map(\.id) == ["inverno-2", "inverno-3"])
        #expect(february.ends == packs.calendar.date(from: DateComponents(year: 2027, month: 2, day: 9)), "until the last of its texts ends")
        #expect(try onNow([winter], 1, 15).first?.texts.map(\.id) == ["inverno-2"], "only the texts whose time it is")
        let december = try #require(try onNow([winter], 12, 10).first)
        #expect(december.title == "Pack inverno" && december.line == nil, "a text in no feature goes by its pack")
        #expect(try onNow([winter], 6, 1).isEmpty)
    }

    @Test func aFeatureNamedLikeItsPackIsStillAnother() throws {
        let window = "12-01..12-24"
        let pack = try packs.pack("natale", [.init(window: window), .init(window: window)], more: packs.feature("Pack natale", ["natale-1"]))
        let features = try onNow([pack], 12, 10)
        #expect(features.map(\.title) == ["Pack natale", "Pack natale"])
        #expect(Set(features.map(\.id)).count == 2)
    }

    @Test func whatEndsFirstComesFirst() throws {
        let news = try packs.pack("cronache", [.init(window: "2027-01-20..2027-03-31")], more: #", "kind": "news""#)
        let carnival = try packs.pack("inverno", [.init(window: "easter-60..easter-47")])
        #expect(try onNow([news, carnival], 2, 1).map(\.pack.id) == ["inverno", "cronache"])
        #expect(try onNow([news, carnival], 4, 1).isEmpty, "a story from the news doesn't come back")
    }

    @Test func oneWithSomethingToReadComesBeforeOneWithout() throws {
        let both = [try packs.pack("a", [.init(window: "12-01..01-06"), .init(window: "12-01..01-06")]), try packs.pack("b", [.init(window: "12-01..01-06")])]
        #expect(try onNow(both, 12, 28).map(\.pack.id) == ["a", "b"])
        #expect(try onNow(both, 12, 28, read: ["a-1", "a-2"]).map(\.pack.id) == ["b", "a"])
    }
}

@Suite struct TextFilterTests {
    let packs = NumberedPacks()

    func entry(_ id: String, title: String = "T", opening: String = "", topics: [String] = [], speakers: Int = 0,
               window: String? = nil, news: Bool = false) throws -> PackText {
        let people = (0..<speakers).map { #"{"name": "P\#($0)", "gender": "f"}"# }.joined(separator: ",")
        let json = """
        {"id": "p-\(id)", "title": "Natale e Capodanno", "level": "A1", "formatVersion": 2, "version": 1, "language": "it",
         "translationLanguage": "en", "releases": []\(news ? #", "kind": "news""# : ""),
         "features": [{"title": "Il referendum", "line": "Why Italians voted no", "texts": ["voto"]}],
         "texts": [{"id": "\(id)", "order": 1, "title": "\(title)", "opening": "\(opening)", "level": "A1", "file": "f", "words": 10,
                    "topics": [\(topics.map { "\"\($0)\"" }.joined(separator: ","))], "speakers": [\(people)]
                    \(window.map { #", "window": "\#($0)""# } ?? "")}]}
        """
        let manifest = try #require(PackManifest.decode(Data(json.utf8)))
        return try #require(PackLibrary(sources: [MemoryPackSource(manifest)]).entries.first)
    }

    func apply(_ filter: TextFilter, to texts: [PackText], new: Set<String> = [], read: Set<String> = []) throws -> [String] {
        filter.apply(to: texts, new: new, read: read, on: try packs.date(12, 28), calendar: packs.calendar).map(\.id)
    }

    @Test func eachKindFindsItsTexts() throws {
        let texts = [try entry("tombola", speakers: 2, window: "12-20..01-06"), try entry("voto", window: "2026-12-22..2027-01-31", news: true),
                     try entry("uovo", window: "easter-28..easter+1"), try entry("mercato", speakers: 1)]
        #expect(try apply(TextFilter(kinds: [.new]), to: texts, new: ["voto"]) == ["voto"])
        #expect(try apply(TextFilter(kinds: [.inSeason]), to: texts) == ["tombola"])
        #expect(try apply(TextFilter(kinds: [.news]), to: texts) == ["voto"])
        #expect(try apply(TextFilter(kinds: [.conversations]), to: texts) == ["tombola"])
        #expect(try apply(TextFilter(kinds: [.unread]), to: texts, read: ["voto", "uovo"]) == ["tombola", "mercato"])
        #expect(try apply(TextFilter(kinds: [.inSeason, .unread]), to: texts, read: ["tombola"]).isEmpty, "all of them have to fit")
    }

    @Test func readTextsComeLast() throws {
        let texts = [try entry("a"), try entry("b"), try entry("c")]
        #expect(try apply(TextFilter(), to: texts, read: ["a"]) == ["b", "c", "a"])
    }

    @Test func aSearchLooksAtWhatATextIsAbout() throws {
        let texts = [try entry("tombola", title: "Una partita a tombola", opening: "È il pomeriggio di Natale", topics: ["games", "family"]),
                     try entry("voto", title: "Un voto lontano da casa", topics: ["politics"])]
        #expect(try apply(TextFilter(query: "TOMBOLA"), to: texts) == ["tombola"])
        #expect(try apply(TextFilter(query: "e il pom"), to: texts) == ["tombola"], "without the accent")
        #expect(try apply(TextFilter(query: "game partita"), to: texts) == ["tombola"], "topics too, in any order")
        #expect(try apply(TextFilter(query: "italians"), to: texts) == ["voto"], "and what the feature is about")
        #expect(try apply(TextFilter(query: "capodanno"), to: texts) == ["tombola", "voto"], "and the collection")
        #expect(try apply(TextFilter(topic: "games"), to: texts) == ["tombola"])
        #expect(TextFilter(query: "  ").isEmpty && !TextFilter(topic: "games").isEmpty)
    }

    @Test func topicsAreCountedTheMostCommonFirst() throws {
        let texts = [try entry("a", topics: ["food", "family"]), try entry("b", topics: ["family"]), try entry("c", topics: ["art"])]
        #expect(texts.topicCounts.map(\.topic) == ["family", "art", "food"])
        #expect(texts.topicCounts.map(\.count) == [2, 1, 1])
    }
}
