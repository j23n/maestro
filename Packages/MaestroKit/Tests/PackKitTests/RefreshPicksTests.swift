import Foundation
import LanguageCore
import Testing
@testable import PackKit

@Suite struct RefreshPicksTests {
    /// A pack source whose texts carry lemma counts, for refresh-pick testing.
    func library() throws -> PackLibrary {
        let texts = [
            // Text 1: heavy on lemmas "a" and "b".
            #"{"id": "pack-1", "order": 1, "title": "T1", "level": "A2", "file": "f", "words": 100, "lemmas": {"it:a:n": 30, "it:b:n": 20, "it:c:n": 5}}"#,
            // Text 2: heavy on lemma "c" only.
            #"{"id": "pack-2", "order": 2, "title": "T2", "level": "A2", "file": "f", "words": 100, "lemmas": {"it:c:n": 40, "it:d:n": 10}}"#,
            // Text 3: no decaying lemmas.
            #"{"id": "pack-3", "order": 3, "title": "T3", "level": "A2", "file": "f", "words": 100, "lemmas": {"it:x:n": 50}}"#,
        ]
        let json = """
        {"id": "pack", "title": "Pack", "level": "A2", "formatVersion": 2, "version": 1, "language": "it",
         "translationLanguage": "en", "releases": [{"version": 1, "date": "2026-01-01", "note": "R1"}],
         "texts": [\(texts.joined(separator: ","))]}
        """
        let manifest = try #require(PackManifest.decode(Data(json.utf8)))
        return PackLibrary(sources: [MemoryPackSource(manifest)])
    }

    @Test func textsWithDecayingLemmasRankHighest() throws {
        let lib = try library()
        let picks = lib.refreshPicks(
            decayingLemmas: ["it:a:n", "it:b:n"],
            opened: [], limit: 3)
        // pack-1 has 50 running words of decaying lemmas; pack-2 and pack-3 have none.
        #expect(picks.map(\.id) == ["pack-1"])
    }

    @Test func mostReinforcingFirst() throws {
        let lib = try library()
        let picks = lib.refreshPicks(
            decayingLemmas: ["it:a:n", "it:c:n"],
            opened: [], limit: 3)
        // pack-1: 30 (a) + 5 (c) = 35; pack-2: 40 (c) = 40. pack-2 wins.
        #expect(picks.map(\.id) == ["pack-2", "pack-1"])
    }

    @Test func openedTextsExcluded() throws {
        let lib = try library()
        let picks = lib.refreshPicks(
            decayingLemmas: ["it:a:n", "it:c:n"],
            opened: ["pack-2"], limit: 3)
        #expect(picks.map(\.id) == ["pack-1"])
    }

    @Test func noDecayingLemmasNoPicks() throws {
        let lib = try library()
        let picks = lib.refreshPicks(decayingLemmas: [], opened: [], limit: 3)
        #expect(picks.isEmpty)
    }

    @Test func limitRespected() throws {
        let lib = try library()
        let picks = lib.refreshPicks(
            decayingLemmas: ["it:a:n", "it:b:n", "it:c:n"],
            opened: [], limit: 1)
        #expect(picks.count == 1)
    }

    @Test func refreshTodayPicksHaveRefreshReason() throws {
        let lib = try library()
        let news = PackNews(baseline: [:])
        let picks = lib.refreshTodayPicks(
            decayingLemmas: ["it:a:n"], opened: [], limit: 3,
            on: Date(), news: news)
        #expect(picks.allSatisfy { $0.reason == .refresh })
        #expect(picks.first?.id == "pack-1")
    }
}
