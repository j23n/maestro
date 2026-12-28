import Foundation
import Testing
import LanguageCore
import LexiconKit
import PackKit
@testable import TalkKit

let tombola = TalkTopic(
    id: "games", title: "Games at home", partner: "Giulia", gender: .female,
    character: "You are Giulia from the text.",
    opening: "Ciao, sono Giulia! E tu, a che cosa giochi a Natale?",
    points: ["Chi vince di solito?", "Ti arrabbi quando perdi?", "Che cosa mangiate?", "Con chi giochi?",
             "Che cosa si vince?", "Vuoi provare la tombola?", "Chi guarda le carte?"])
let text = TalkText(title: "Una partita a tombola", level: "A2", body: "Nonno: Giulia, prendi un cioccolatino!")

func answer(_ point: String = "", help: Bool = false, _ reply: String = "Io perdo!") -> TalkReply {
    TalkReply(meaning: "", needsHelp: help, point: point, reply: reply)
}

@Suite struct TalkConversationTests {
    @Test func eachPointComesUpOnce() {
        var talk = TalkConversation(topic: tombola)
        talk.say("Gioco a carte.")
        #expect(talk.prompt().contains("B: Ti arrabbi quando perdi?"))
        talk.receive(answer("b:"))
        talk.say("Sì!")
        #expect(!talk.prompt().contains("Ti arrabbi quando perdi?"))
        #expect(talk.prompt().contains("A: Chi vince di solito?"))
    }

    /// Two questions of the model's own in a row are how a conversation drifts off its subject.
    @Test func aFollowUpIsFollowedByAPoint() {
        var talk = TalkConversation(topic: tombola)
        talk.say("Mio fratello ha vinto un cavallo.")
        #expect(talk.prompt().contains("something surprising"))
        talk.receive(answer())
        talk.say("Sì, un cavallo.")
        #expect(!talk.prompt().contains("something surprising"))
        talk.receive(answer("A"))
        talk.say("Mia zia.")
        #expect(talk.prompt().contains("something surprising"))
    }

    @Test func askingForHelpUsesUpNeitherAnAnswerNorAPoint() {
        var talk = TalkConversation(topic: tombola)
        for _ in 0..<10 {
            talk.say("Che cosa significa?")
            talk.receive(answer("A", help: true))
        }
        #expect(!talk.isOver)
        #expect(talk.pointsLeft.count == tombola.points.count)
    }

    @Test func theButtonForHelpNeverCountsAsAnAnswer() {
        var talk = TalkConversation(topic: tombola)
        for _ in 0..<10 {
            talk.askForHelp(in: .it)
            #expect(!talk.prompt().contains("POINTS LEFT") && !talk.prompt().contains("This is the end"))
            #expect(talk.fallback(for: answer("A"))?.reply == talk.lines.last { $0.speaker == .partner }?.text)
            talk.receive(answer("A"))
        }
        #expect(!talk.isOver && talk.pointsLeft.count == tombola.points.count)
    }

    @Test func theSixthAnswerEndsIt() {
        var talk = TalkConversation(topic: tombola)
        for letter in ["A", "B", "C", "D", "E"] {
            talk.say("Sì.")
            #expect(!talk.prompt().contains("This is the end"))
            talk.receive(answer(letter))
        }
        talk.say("Sì.")
        #expect(talk.prompt().contains("This is the end"))
        // A question on the last turn gets its answer, and the learner another go.
        talk.receive(answer("", help: true))
        #expect(!talk.isOver)
        talk.say("Ah, sì.")
        #expect(talk.prompt().contains("This is the end"))
        talk.receive(answer("", "Ciao!"))
        #expect(talk.isOver)
        talk.say("Ciao!")
        #expect(talk.lines.last?.text == "Ciao!" && talk.lines.last?.speaker == .partner)
    }

    @Test func onlyOneSideSpeaksAtATime() {
        var talk = TalkConversation(topic: tombola)
        talk.receive(answer("A"))
        #expect(talk.lines.count == 1)
        talk.say("Sì.")
        talk.say("No.")
        #expect(talk.lines.map(\.text) == [tombola.opening, "Sì."])
    }

    @Test func instructionsCarryTheCharacterTheTextAndTheLevel() {
        let instructions = TalkConversation(topic: tombola).instructions(text: text, language: .it)
        for part in ["You are Giulia from the text.", "Italian only, at level A2", "prendi un cioccolatino"] {
            #expect(instructions.contains(part))
        }
    }
}

@Suite struct TalkTextTests {
    /// The pipeline writes `talk` into the text's file.
    @Test func aPackSaysWhatToTalkAbout() throws {
        let json = """
            {"id": "natale-04", "title": "Una partita a tombola", "level": "A2", "collection": "natale", "questions": [],
             "blocks": [{"type": "prose", "text": "È Natale.", "sentences": []},
                        {"type": "dialogue", "speaker": "Nonno", "gender": "m", "text": "Novanta!", "sentences": []}],
             "talk": {"coreRank": 1500, "topics": [{"id": "natale-04.games", "title": "Games at home", "partner": "Giulia",
                "gender": "f", "character": "You are Giulia.", "opening": "E tu?", "points": ["Chi vince?"]}]}}
            """
        let text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
        #expect(text.talk?.coreRank == 1500)
        #expect(text.talk?.topics.first?.partner == "Giulia" && text.talk?.topics.first?.gender == .female)
        #expect(TalkText(text).body == "È Natale.\nNonno: Novanta!")
        let without = try JSONDecoder().decode(
            ReadingText.self, from: Data(json.replacingOccurrences(of: "\"talk\"", with: "\"later\"").utf8))
        #expect(without.talk == nil)
    }
}

@Suite struct ReplyCheckTests {
    /// A dictionary with a few common words, a rare one and a contraction's parts.
    static func lookup() throws -> Lookup {
        let db = try SQLiteDatabase.inMemory()
        try db.execute("""
            CREATE TABLE meta (key TEXT, value TEXT);
            CREATE TABLE lemma (id TEXT, headword TEXT, headword_fold TEXT, pos TEXT, gender TEXT, freq_rank INTEGER, retired INTEGER DEFAULT 0);
            CREATE TABLE sense (id TEXT, lemma_id TEXT, ord INTEGER, gloss TEXT, retired INTEGER DEFAULT 0);
            CREATE TABLE form (form TEXT, form_fold TEXT, lemma_id TEXT, tag TEXT);
            """)
        for (id, rank) in [("it:nonna:n", 400), ("it:in:prep", 5), ("it:il:art", 1), ("it:casa:n", 90), ("it:vincere:v", 300),
                           ("it:cioccolatino:n", 7761), ("it:tombola:n", 12779), ("it:zufolo:n", 40000), ("it:gazza:n", 30000)] {
            let parts = id.split(separator: ":")
            try db.execute("""
                INSERT INTO lemma VALUES ('\(id)', '\(parts[1])', '\(parts[1])', '\(parts[2])', NULL, \(rank), 0);
                INSERT INTO form VALUES ('\(parts[1])', '\(parts[1])', '\(id)', '');
                """)
        }
        try db.execute("""
            INSERT INTO form VALUES ('gazze', 'gazze', 'it:gazza:n', 'fp');
            INSERT INTO form VALUES ('vince', 'vince', 'it:vincere:v', 'ind.pres.3s');
            INSERT INTO form VALUES ('cioccolatini', 'cioccolatini', 'it:cioccolatino:n', 'mp');
            INSERT INTO lemma VALUES ('it:Roma:propn', 'Roma', 'roma', 'propn', NULL, NULL, 0);
            INSERT INTO form VALUES ('Roma', 'roma', 'it:Roma:propn', '');
            INSERT INTO lemma VALUES ('it:Vince:propn', 'Vince', 'vince', 'propn', NULL, NULL, 0);
            INSERT INTO form VALUES ('Vince', 'vince', 'it:Vince:propn', '');
            """)
        return Lookup(content: ContentDatabase(database: db))
    }

    static func check() throws -> ReplyCheck {
        ReplyCheck(lookup: try lookup(), coreRank: 1500, text: text, topic: tombola)
    }

    @Test func findsWordsTheDictionaryLacks() throws {
        let result = try Self.check().check("Nella casa la nonna vince cioccolatini, Giulia! Frobla?")
        #expect(result == .init(unknown: ["Frobla"], hard: []))
        #expect(!result.isFine)
    }

    @Test func oneHardWordIsFine() throws {
        var check = try Self.check()
        #expect(check.check("La nonna vince la gazza.").hard == ["gazza"])
        #expect(check.check("La nonna vince la gazza.").isFine)
        #expect(check.check("La gazza, la gazze.").hard == ["gazza"])
        #expect(!check.check("La gazza, lo zufolo.").isFine)
        check.learnerSaid("Uno zufolo!")
        #expect(check.check("La gazza, lo zufolo.").hard == ["gazza"])
    }

    @Test func namesInTheDictionaryAreNeverHard() throws {
        let lookup = try Self.lookup()
        #expect(lookup.readingsInText(of: "Roma").map(\.lemma.id) == ["it:Roma:propn"])
        #expect(lookup.readings(for: "vince").map(\.lemma.id) == ["it:vincere:v", "it:Vince:propn"])
        #expect(try Self.check().check("La nonna, Roma, la gazza.") == .init(unknown: [], hard: ["gazza"]))
    }

    @Test func aNameTheLearnerGaveMayComeBack() throws {
        var check = try Self.check()
        #expect(check.check("Vince Kevin!").unknown == ["Kevin"])
        check.learnerSaid("Vincuto Kevin.")
        #expect(check.check("Vince Kevin!").isFine)
        #expect(check.check("Kevin vincuto!").unknown == ["vincuto"])
    }

    @Test func aWordTheDictionaryLacksIsNeverShown() {
        var talk = TalkConversation(topic: tombola)
        talk.say("Gioco a carte.")
        let bad = ReplyCheck.Result(unknown: ["frobla"], hard: ["gazza"])
        let reply = answer("C", "Frobla!")
        #expect(talk.verdict(on: reply, bad, isSecond: false) == .askAgain(avoiding: ["frobla", "gazza"]))
        #expect(talk.prompt(avoiding: ["frobla"]).contains("Don't use these words"))
        #expect(talk.verdict(on: reply, bad, isSecond: true) == .show(answer("C", "Che cosa mangiate?")))
        #expect(talk.verdict(on: answer("", help: true, "Frobla?"), bad, isSecond: true)
            == .show(answer("", help: true, tombola.opening)))
        let hard = ReplyCheck.Result(unknown: [], hard: ["gazza", "zufolo"])
        #expect(talk.verdict(on: reply, hard, isSecond: true) == .show(reply))
    }

    @Test func aReplyToSomebodyInDistressIsShownAndEndsIt() {
        var talk = TalkConversation(topic: tombola)
        talk.say("Sto molto male.")
        let reply = TalkReply(meaning: "", concern: true, needsHelp: true, point: "", reply: "I'm sorry to hear that.")
        #expect(talk.verdict(on: reply, .init(unknown: ["sorry", "hear"], hard: []), isSecond: false) == .show(reply))
        talk.receive(reply)
        #expect(talk.isOver)
    }
}

@Suite struct TalkTipTests {
    @Test func ignoresCapitalsPunctuationAndAccents() {
        #expect(!TalkTip.changes("perche la nonna e fortunata", to: "Perché la nonna è fortunata.", in: .it))
        #expect(TalkTip.changes("Mio fratello ha vincuto", to: "Mio fratello ha vinto.", in: .it))
        #expect(!TalkTip.changes("wir schmuecken den Baum", to: "Wir schmücken den Baum.", in: .de))
        #expect(TalkTip.changes("Ich hatte gern Tee", to: "Ich hätte gern Tee.", in: .de))
        #expect(!TalkTip.changes("Sì", to: "", in: .it))
    }

    @Test func aTipTeachesTheWordsThatChanged() {
        #expect(TalkTip.newWords(in: "Ieri sono uscito con Marco.", said: "ieri ho uscito con marco", language: .it) == ["sono"])
        #expect(TalkTip.newWords(in: "Ich trinke Milch und Milch.", said: "Ich trinke milk", language: .de) == ["Milch", "und"])
    }

    @Test func judgingShowsTheConversationAndTheCorrection() {
        var talk = TalkConversation(topic: tombola)
        talk.say("di natale voi dire?")
        let prompt = TalkTip.prompt(talk, corrected: "Vuoi dire a Natale?")
        #expect(prompt.contains("Partner: \(tombola.opening)\nLearner: di natale voi dire?"))
        #expect(prompt.hasSuffix("Corrected version: Vuoi dire a Natale?"))
        #expect(!TalkTip.Judgment(sameMeaning: true, correctAndNatural: false).isGood)
    }
}
