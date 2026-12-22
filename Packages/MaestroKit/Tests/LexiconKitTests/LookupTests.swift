import Foundation
import Testing
import LanguageCore
@testable import LexiconKit

func fixtureDatabase() throws -> ContentDatabase {
    let url = try #require(Bundle.module.url(forResource: "content", withExtension: "sqlite", subdirectory: "Fixtures"))
    return try ContentDatabase(path: url.path)
}

@Suite struct LookupTests {
    @Test func exactHeadword() throws {
        let lookup = Lookup(content: try fixtureDatabase())
        guard case .readings(let readings) = lookup.lookup("treno") else {
            Issue.record("expected readings"); return
        }
        #expect(readings.first?.lemma.id == "it:treno:n")
    }

    @Test func inflectedFormShowsParse() throws {
        let lookup = Lookup(content: try fixtureDatabase())
        guard case .readings(let readings) = lookup.lookup("andavamo") else {
            Issue.record("expected readings"); return
        }
        let r = try #require(readings.first)
        #expect(r.lemma.id == "it:andare:v")
        #expect(r.formTag?.description == "ind.impf.1p")
        #expect(r.analysis == "andare · indicativo imperfetto · noi")
    }

    @Test func namesAreFoundHoweverTheyAreTyped() throws {
        let lookup = Lookup(content: try fixtureDatabase())
        for typed in ["bologna", "Bologna"] {
            guard case .readings(let readings) = lookup.lookup(typed) else {
                Issue.record("expected readings for \(typed)"); continue
            }
            #expect(readings.map(\.lemma.id) == ["it:Bologna:propn"])
        }
    }

    @Test func aNameComesAfterTheOtherReadings() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("""
            CREATE TABLE meta (key TEXT, value TEXT);
            CREATE TABLE lemma (id TEXT, headword TEXT, headword_fold TEXT, pos TEXT, gender TEXT, freq_rank INTEGER, retired INTEGER DEFAULT 0);
            CREATE TABLE sense (id TEXT, lemma_id TEXT, ord INTEGER, gloss TEXT, retired INTEGER DEFAULT 0);
            CREATE TABLE form (form TEXT, form_fold TEXT, lemma_id TEXT, tag TEXT);
            INSERT INTO lemma VALUES ('it:Vince:propn', 'Vince', 'vince', 'propn', NULL, NULL, 0);
            INSERT INTO form VALUES ('Vince', 'vince', 'it:Vince:propn', '');
            INSERT INTO lemma VALUES ('it:vincere:v', 'vincere', 'vincere', 'v', NULL, 300, 0);
            INSERT INTO form VALUES ('vince', 'vince', 'it:vincere:v', 'ind.pres.3s');
            """)
        let readings = Lookup(content: ContentDatabase(database: db)).readings(for: "vince")
        #expect(readings.map(\.lemma.id) == ["it:vincere:v", "it:Vince:propn"])
    }

    @Test func ambiguousFormListsEveryReading() throws {
        let lookup = Lookup(content: try fixtureDatabase())
        guard case .readings(let readings) = lookup.lookup("pesche") else {
            Issue.record("expected readings"); return
        }
        #expect(Set(readings.map(\.lemma.id)) == ["it:pesca:n", "it:pesca:n:2"])
    }

    @Test func accentInsensitiveSuggestion() throws {
        let lookup = Lookup(content: try fixtureDatabase())
        switch lookup.lookup("ando") {
        case .readings(let r): #expect(r.contains { $0.lemma.id == "it:andare:v" })
        case .suggestions(let s): #expect(s.contains { $0.id == "it:andare:v" })
        default: Issue.record("expected a hit for ando")
        }
    }

    @Test func contractionsAreThePrepositionAndTheArticle() throws {
        let lookup = Lookup(content: try fixtureDatabase())
        for (word, preposition, parts) in [("nella", "it:in:prep", ["in", "la"]), ("agli", "it:a:prep", ["a", "gli"]),
                                           ("dal", "it:da:prep", ["da", "il"]), ("Nell'", "it:in:prep", ["in", "l'"])] {
            guard case .readings(let readings) = lookup.lookup(word) else {
                Issue.record("expected readings for \(word)"); continue
            }
            #expect(readings.prefix(2).map(\.lemma.id) == [preposition, "it:il:art"])
            #expect(readings.first?.via == .contraction(parts: parts))
        }
        guard case .readings(let elided) = lookup.lookup("dall’estate") else {
            Issue.record("expected readings"); return
        }
        #expect(elided.map(\.lemma.id) == ["it:da:prep", "it:il:art", "it:estate:n"])
    }

    @Test func severalWordsOfferTranslation() throws {
        let lookup = Lookup(content: try fixtureDatabase())
        #expect(lookup.lookup("il treno parte presto") == .phrase("il treno parte presto"))
    }

    @Test func emptyInput() throws {
        #expect(Lookup(content: try fixtureDatabase()).lookup("   ") == .empty)
    }

    @Test func englishSearch() throws {
        let db = try fixtureDatabase()
        #expect(db.englishMatches("grandfather").contains { $0.id == "it:nonno:n" })
    }

    @Test func entryHasSenses() throws {
        let entry = try #require(try fixtureDatabase().entry("it:andare:v"))
        #expect(entry.senses.first?.gloss == "to go")
        #expect(entry.auxiliary == "essere")
    }

    @Test func cliticCandidates() {
        let c = CliticSplitter.candidates(for: "dammelo")
        #expect(c.contains { $0.base == "da'" && $0.clitics == ["me", "lo"] })
    }
}
