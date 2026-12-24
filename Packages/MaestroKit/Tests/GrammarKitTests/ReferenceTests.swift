import Foundation
import Testing
import LanguageCore
import LexiconKit
@testable import GrammarKit

@Suite struct GrammarSegmentTests {
    @Test func anExampleStandsApartWithItsEnglish() {
        #expect(GrammarSegment.split("Description and background: *Era tardi e pioveva.* (It was late and it was raining.)") == [
            .text("Description and background:"),
            .example("Era tardi e pioveva.", english: "It was late and it was raining."),
        ])
    }

    @Test func formsStayInTheText() {
        let line = "-are verbs change **a** to **e**: *parlerò*, not *parlarò*."
        #expect(GrammarSegment.split(line) == [.text(line)])
        #expect(GrammarSegment.split("*Si vendono biglietti* (Tickets are sold).")
            == [.text("*Si vendono biglietti* (Tickets are sold).")])
    }

    @Test func textGoesOnAfterAnExample() {
        #expect(GrammarSegment.split("*Voglio vederlo.* (I want to see it.) *Guardala!* (Look at her!); in **bold** too") == [
            .example("Voglio vederlo.", english: "I want to see it."),
            .example("Guardala!", english: "Look at her!"),
            .text("; in **bold** too"),
        ])
    }

    @Test func boldAndParenthesesInsideAnExample() {
        #expect(GrammarSegment.split("*…, weil ich arbeiten **muss**.* (…, because I have to work.)")
            == [.example("…, weil ich arbeiten **muss**.", english: "…, because I have to work.")])
        #expect(GrammarSegment.split("*Weil ich krank bin, **bleibe** ich zu Hause.* (I'm staying home.)")
            == [.example("Weil ich krank bin, **bleibe** ich zu Hause.", english: "I'm staying home.")])
        #expect(GrammarSegment.split("Age: *Ich bin dreißig (Jahre alt).* (I'm thirty (years old).)")
            == [.text("Age:"), .example("Ich bin dreißig (Jahre alt).", english: "I'm thirty (years old).")])
        #expect(GrammarSegment.split("The *ich **bin*** form") == [.text("The *ich **bin*** form")])
    }

    /// The content build finds the same examples (tools/tests/test_reference.py): help looks an example up by
    /// its text without Markdown.
    @Test func theContentBuildFindsTheSameExamples() throws {
        struct Case: Decodable {
            let markdown: String
            let examples: [[String]]
        }
        let url = try #require(Bundle.module.url(forResource: "reference-examples", withExtension: "json", subdirectory: "Fixtures"))
        for example in try JSONDecoder().decode([Case].self, from: Data(contentsOf: url)) {
            let found = GrammarSegment.split(example.markdown).compactMap { segment -> [String]? in
                guard case .example(let sentence, let english) = segment else { return nil }
                return [sentence.replacingOccurrences(of: "**", with: ""), english]
            }
            #expect(found == example.examples)
        }
    }

    @Test func aLoneAsteriskIsText() {
        #expect(GrammarSegment.split("a * b") == [.text("a * b")])
    }
}

@Suite struct ReadingsInTextTests {
    @Test func theMostFrequentLemmaComesFirst() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("""
            CREATE TABLE meta (key TEXT, value TEXT);
            CREATE TABLE id_redirect (old_id TEXT, new_id TEXT);
            CREATE TABLE lemma (id TEXT, headword TEXT, pos TEXT, gender TEXT, freq_rank INTEGER, retired INTEGER);
            INSERT INTO lemma VALUES ('it:era:n', 'era', 'n', 'f', 900, 0), ('it:essere:v', 'essere', 'v', NULL, 2, 0),
              ('it:erare:v', 'erare', 'v', NULL, NULL, 0);
            CREATE TABLE sense (id TEXT, lemma_id TEXT, ord INTEGER, gloss TEXT, retired INTEGER);
            CREATE TABLE form (form TEXT, lemma_id TEXT, tag TEXT);
            INSERT INTO form VALUES ('era', 'it:era:n', ''), ('era', 'it:essere:v', 'ind.impf.3s'), ('era', 'it:erare:v', 'ind.pres.3s');
            """)
        let lookup = Lookup(content: ContentDatabase(database: db))
        #expect(lookup.readingsInText(of: "Era").map(\.lemma.id) == ["it:essere:v", "it:era:n", "it:erare:v"])
        #expect(lookup.readingsInText(of: "xyz").isEmpty)
        // The word's place in its sentence, when the caller knows it, comes before how frequent it is.
        #expect(lookup.readingsInText(of: "Era", pos: ["n"]).first?.lemma.id == "it:era:n")
    }

    @Test func smallWordsAreWhatTheyUsuallyAre() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("""
            CREATE TABLE meta (key TEXT, value TEXT);
            CREATE TABLE lemma (id TEXT, headword TEXT, pos TEXT, gender TEXT, freq_rank INTEGER, retired INTEGER);
            INSERT INTO lemma VALUES ('it:di:prep', 'di', 'prep', NULL, 40, 0), ('it:dovere:v', 'dovere', 'v', NULL, 8, 0),
              ('it:a:prep', 'a', 'prep', NULL, 12, 0), ('it:il:art', 'il', 'art', NULL, 3, 0), ('it:aglio:n', 'aglio', 'n', 'm', 1, 0);
            CREATE TABLE sense (id TEXT, lemma_id TEXT, ord INTEGER, gloss TEXT, retired INTEGER);
            CREATE TABLE form (form TEXT, lemma_id TEXT, tag TEXT);
            INSERT INTO form VALUES ('di', 'it:di:prep', ''), ('di', 'it:dovere:v', 'ind.pres.3s'), ('agli', 'it:aglio:n', 'mp');
            """)
        let lookup = Lookup(content: ContentDatabase(database: db))
        #expect(lookup.readingsInText(of: "di").map(\.lemma.id) == ["it:di:prep", "it:dovere:v"])
        #expect(lookup.readingsInText(of: "agli").map(\.lemma.id) == ["it:a:prep", "it:il:art", "it:aglio:n"])
        // Unless their place in the sentence says otherwise.
        #expect(lookup.readingsInText(of: "di", pos: ["v"]).map(\.lemma.id) == ["it:dovere:v", "it:di:prep"])
        #expect(lookup.readingsInText(of: "agli", pos: ["n"]).map(\.lemma.id) == ["it:aglio:n", "it:a:prep", "it:il:art"])
        #expect(lookup.readingsInText(of: "di").first.flatMap { Lookup.gloss(inText: $0.lemma) } == "of; from")
        #expect(lookup.readingsInText(of: "agli", pos: ["prep"]).map(\.lemma.id) == ["it:a:prep", "it:il:art", "it:aglio:n"])
    }
}

@Suite struct ReferenceSearchTests {
    let content: ContentDatabase

    init() throws {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("""
            CREATE TABLE grammar_topic (id TEXT, title TEXT, level TEXT, summary TEXT, body TEXT, ord INTEGER, forms TEXT);
            INSERT INTO grammar_topic VALUES
              ('imperfetto', 'Imperfetto', 'A2', 'Habits in the past: "used to".', '', 2, 'ind.impf'),
              ('passato-prossimo', 'Passato prossimo', 'A1', 'What happened.', '', 1, 'ind.pp'),
              ('condizionale-passato', 'Past conditional', 'B2', 'Would have done.', '', 3, 'cond.pass');
            CREATE TABLE phrase_function (id TEXT, level TEXT, name TEXT, label TEXT, situation TEXT, ord INTEGER);
            INSERT INTO phrase_function VALUES
              ('ask-price', 'A1', 'Asking the price', 'chiedere il prezzo', 'In a café or shop', 1),
              ('order', 'A1', 'Ordering food or drink', 'ordinare', 'In a café or shop', 0);
            CREATE TABLE phrase (function_id TEXT, ord INTEGER, text TEXT, english TEXT);
            INSERT INTO phrase VALUES
              ('order', 1, 'Vorrei un cornetto.', 'I''d like a croissant.'),
              ('order', 0, 'Un caffè, per favore.', 'A coffee, please.'),
              ('ask-price', 0, 'Quanto costa?', 'How much does it cost?');
            """)
        content = ContentDatabase(database: db)
    }

    @Test func aPagesOwnSentenceComesWithItsAnalysis() throws {
        let db = try SQLiteDatabase.inMemory()
        #expect(ContentDatabase(database: db).referenceSentence("Domani parto.") == nil)
        try db.execute("""
            CREATE TABLE reference_sentence (text TEXT PRIMARY KEY, sentence TEXT);
            INSERT INTO reference_sentence VALUES ('Domani parto.', '{"id": ""}');
            """)
        #expect(ContentDatabase(database: db).referenceSentence("Domani parto.") == #"{"id": ""}"#)
        #expect(ContentDatabase(database: db).referenceSentence("Parto.") == nil)
    }

    @Test func functionsCarryTheirPhrases() {
        let functions = content.phraseFunctions()
        #expect(functions.map(\.id) == ["order", "ask-price"])
        #expect(functions.first?.phrases.map(\.text) == ["Un caffè, per favore.", "Vorrei un cornetto."])
        #expect(functions.first?.phrases.first?.english == "A coffee, please.")
    }

    @Test func topicsKnowTheTensesTheyTeach() {
        let topic = content.grammarTopic("imperfetto")
        #expect(topic?.teaches(.ind, .impf) == true && topic?.teaches(.ind, .pres) == false)
    }

    @Test func findsTopicsTitlesFirst() {
        let topics = content.grammarTopics()
        #expect(ReferenceSearch.topics("past", in: topics).map(\.id) == ["condizionale-passato", "imperfetto"])
        #expect(ReferenceSearch.topics("PASSATO p", in: topics).map(\.id) == ["passato-prossimo"])
        #expect(ReferenceSearch.topics("perfetto", in: topics).map(\.id) == ["imperfetto"])
        #expect(ReferenceSearch.topics("p", in: topics).isEmpty && ReferenceSearch.topics("", in: topics).isEmpty)
    }

    @Test func findsPhrasesInEitherLanguageWithoutAccents() {
        let functions = content.phraseFunctions()
        #expect(ReferenceSearch.functions("order", in: functions).map(\.id) == ["order"])
        #expect(ReferenceSearch.functions("caffe", in: functions).map(\.id) == ["order"])
        #expect(ReferenceSearch.functions("cost", in: functions).map(\.id) == ["ask-price"])
        #expect(ReferenceSearch.functions("rink", in: functions).map(\.id) == ["order"])
        #expect(ReferenceSearch.functions("ink", in: functions).isEmpty)
    }
}
