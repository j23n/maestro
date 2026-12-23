import Foundation
import LanguageCore
import Testing
@testable import PackKit

@Suite struct LevelChoiceTests {
    /// A collection with one text at each of these levels.
    func texts(_ levels: [String]) throws -> [PackText] {
        let texts = levels.enumerated().map { n, level in
            #"{"id": "a-\#(n + 1)", "order": \#(n + 1), "title": "T", "level": "\#(level)", "file": "f", "words": 10}"#
        }
        let json = """
        {"id": "a", "title": "A", "level": "A1", "formatVersion": 2, "version": 1, "language": "it",
         "translationLanguage": "en", "releases": [], "texts": [\(texts.joined(separator: ","))]}
        """
        return PackLibrary(sources: [MemoryPackSource(try #require(PackManifest.decode(Data(json.utf8))))]).entries
    }

    @Test func startsAtTheLearnersLevel() throws {
        let texts = try texts(["A1", "A2", "A2", "B1"])
        let level = LevelChoice().level(for: .a2, language: .it, among: texts)
        #expect(level == .a2)
        #expect(texts.at(level).map(\.id) == ["a-2", "a-3"])
    }

    @Test func aPickReplacesTheLearnersLevel() throws {
        let texts = try texts(["A1", "A2", "B1"])
        var choice = LevelChoice()
        choice.choose(.b1, for: .a2, language: .it)
        #expect(choice.level(for: .a2, language: .it, among: texts) == .b1)
        choice.choose(nil, for: .a2, language: .it)
        #expect(choice.level(for: .a2, language: .it, among: texts) == nil)
        #expect(texts.at(nil).count == 3)
    }

    @Test func aPickEndsWithTheLevelOrLanguageItWasMadeAt() throws {
        let texts = try texts(["A1", "A2", "B1"])
        var choice = LevelChoice()
        choice.choose(nil, for: .a2, language: .it)
        #expect(choice.level(for: .b1, language: .it, among: texts) == .b1)
        #expect(choice.level(for: .a2, language: .de, among: texts) == .a2)
    }

    @Test func aCollectionWithoutTheLevelShowsAllOfIt() throws {
        let texts = try texts(["A1", "A1"])
        #expect(LevelChoice().level(for: .a2, language: .it, among: texts) == nil)
    }

    @Test func listsTheLevelsThereAre() throws {
        #expect(try texts(["B1", "A1", "B1"]).levels == [.a1, .b1])
        #expect(try texts([]).levels == [])
    }
}
