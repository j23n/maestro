import Foundation
import Testing
@testable import PackKit

/// A source that holds one manifest and answers every file with its pack's version, as a text's title.
struct MemoryPackSource: PackSource {
    let manifest: PackManifest

    init(_ manifest: PackManifest) { self.manifest = manifest }

    func manifests() -> [PackManifest] { [manifest] }

    func contents(of file: String, inPack packID: String) throws -> Data {
        Data(#"{"id": "x", "title": "v\#(manifest.version)", "level": "A1", "collection": "a", "blocks": [], "questions": []}"#.utf8)
    }
}

@Suite struct PackLibraryTests {
    /// A pack at a version, its texts given as manifest entries' extra keys by number.
    func source(version: Int, _ texts: [Int: String]) throws -> MemoryPackSource {
        let entries = texts.sorted { $0.key < $1.key }.map { n, extra in
            """
            {"id": "a-0\(n)", "order": \(n), "title": "Text \(n)", "level": "A1", "file": "texts/a-0\(n).json", "words": 10\(extra)}
            """
        }
        let releases = (0..<version).reversed().map {
            #"{"version": \#($0 + 1), "date": "2027-0\#($0 + 1)-15", "note": "Release \#($0 + 1)"}"#
        }
        let json = """
        {"id": "a", "title": "A", "level": "A1", "formatVersion": 2, "version": \(version), "language": "it",
         "translationLanguage": "en", "releases": [\(releases.joined(separator: ","))], "texts": [\(entries.joined(separator: ","))]}
        """
        return MemoryPackSource(try #require(PackManifest.decode(Data(json.utf8))))
    }

    @Test func theHighestVersionWinsWhereverItIs() throws {
        let old = try source(version: 1, [1: ""]), new = try source(version: 2, [1: "", 2: ""])
        for sources in [[old, new], [new, old]] {
            let library = PackLibrary(sources: sources)
            #expect(library.packs.map(\.version) == [2])
            #expect(library.entries.map(\.id) == ["a-01", "a-02"])
            #expect(try library.load("a-01").title == "v2")
        }
    }

    @Test func aTextTheHighestVersionDroppedIsGone() throws {
        let library = PackLibrary(sources: [try source(version: 1, [1: "", 2: ""]), try source(version: 2, [1: ""])])
        #expect(library.entries.map(\.id) == ["a-01"])
        #expect(library.needsUpdate.isEmpty)
        #expect(throws: PackError.self) { try library.load("a-02") }
    }

    @Test func aTextThatIsTooNewFallsBackToAnOlderCopy() throws {
        let tooNew = #", "format": 99"#
        let library = PackLibrary(sources: [try source(version: 1, [1: ""]), try source(version: 2, [1: tooNew, 2: tooNew, 3: ""])])
        #expect(library.entries.map(\.id) == ["a-01", "a-03"])
        #expect(try library.load("a-01").title == "v1")
        #expect(library.needsUpdate.map(\.id) == ["a-02"])
    }

    @Test func aTextWaitsForItsGrammarPage() throws {
        let extra = #", "grammar": {"introduces": ["gerundio"], "uses": []}"#
        let pack = try source(version: 1, [1: "", 2: extra])
        #expect(PackLibrary(sources: [pack], topics: ["articles"]).needsUpdate.map(\.id) == ["a-02"])
        #expect(PackLibrary(sources: [pack], topics: ["articles", "gerundio"]).needsUpdate.isEmpty)
        #expect(PackLibrary(sources: [pack]).needsUpdate.isEmpty)
    }

    @Test func aManifestInANewerFormatIsSkipped() {
        #expect(PackManifest.decode(Data(#"{"formatVersion": 3, "everything": "else changed"}"#.utf8)) == nil)
    }

    @Test func lemmaCountsComeFromTheManifests() throws {
        let library = PackLibrary(sources: [try source(version: 1, [
            1: #", "lemmas": {"it:casa:n": 1, "it:il:art": 4}"#, 2: #", "lemmas": {"it:casa:n": 3}"#,
        ])])
        #expect(library.lemmaCounts["a-01"] == ["it:casa:n": 1, "it:il:art": 4])
        #expect(library.texts(using: "it:casa:n") == ["a-02", "a-01"])
        #expect(library.texts(using: "it:cane:n").isEmpty)
    }

    @Test func textsReleasedAfterTheBaselineAreNewForAWhile() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        func date(_ month: Int, _ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 12)))
        }
        let library = PackLibrary(sources: [try source(version: 2, [1: #", "since": 1"#, 2: #", "since": 2"#, 3: ""])])
        func new(_ baseline: [String: Int], on date: Date) -> [String] {
            let news = PackNews(baseline: baseline)
            return library.entries.filter { news.isNew($0, on: date, calendar: calendar) }.map(\.id)
        }
        let february = try date(2, 20), april = try date(4, 20)
        #expect(new(["a": 1], on: february) == ["a-02"])
        #expect(new(["a": 2], on: february).isEmpty)
        #expect(new([:], on: february) == ["a-01", "a-02"], "a pack the learner didn't have is new as a whole")
        #expect(new(["a": 1], on: april).isEmpty, "two months later it isn't new")
        #expect(PackNews.firstBaseline(for: library, usedBefore: false) == ["a": 2])
    }

    /// Someone who had the app before it kept versions: the texts it had then aren't new, later ones are.
    @Test func earlierLearnersStartFromTheFirstReleases() throws {
        func pack(_ id: String, _ dates: [String]) throws -> MemoryPackSource {
            let releases = dates.enumerated().reversed().map { #"{"version": \#($0 + 1), "date": "\#($1)", "note": ""}"# }
            let json = """
            {"id": "\(id)", "title": "\(id)", "level": "A1", "formatVersion": 2, "version": \(dates.count), "language": "it",
             "translationLanguage": "en", "releases": [\(releases.joined(separator: ","))], "texts": []}
            """
            return MemoryPackSource(try #require(PackManifest.decode(Data(json.utf8))))
        }
        let library = PackLibrary(sources: [try pack("old", ["2026-10-31", "2026-12-22"]), try pack("festive", ["2026-12-22"]),
                                            try pack("quick", ["2026-10-31", "2026-11-20"])])
        #expect(PackNews.firstBaseline(for: library, usedBefore: true) == ["old": 1, "quick": 2])
        #expect(PackNews.firstBaseline(for: library, usedBefore: false) == ["old": 2, "festive": 1, "quick": 2])
    }
}
