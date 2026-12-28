import Foundation
import Testing
import LanguageCore
@testable import PackKit

@Suite struct TextExamplesTests {
    let text: ReadingText

    init() throws {
        let json = """
        {"id": "bar", "title": "Al bar", "level": "A1", "collection": "c", "questions": [], "blocks": [
          {"type": "dialogue", "speaker": "Barista", "text": "Desidera?", "sentences": [
            {"id": "s1", "r": [0, 9], "text": "Desidera?", "translation": "What would you like?", "fn": ["offer-service"],
             "tokens": [{"t": "Desidera", "r": [0, 8], "form": "ind.pres.3s"}]}]},
          {"type": "dialogue", "speaker": "Sara", "text": "Un caffè.", "sentences": [
            {"id": "s2", "r": [0, 9], "text": "Un caffè.", "translation": "A coffee.", "fn": ["order"], "tokens": []}]},
          {"type": "dialogue", "speaker": "Barista", "text": "Ecco a lei.", "sentences": [
            {"id": "s3", "r": [0, 11], "text": "Ecco a lei.", "translation": "Here you are.", "fn": ["give-something"], "tokens": []}]},
          {"type": "prose", "text": "Siamo andati via. Era tardi.", "sentences": [
            {"id": "s4", "r": [0, 17], "text": "Siamo andati via.", "translation": "We left.",
             "tokens": [{"t": "Siamo", "r": [0, 5], "form": "ind.pres.1p"}, {"t": "andati", "r": [6, 6], "form": "part.pass"},
                        {"t": "via", "r": [13, 3], "grammar": ["place"]}],
             "units": [{"tokens": [0, 1], "surface": "Siamo andati", "form": "ind.pp.1p+e", "grammar": ["passato-prossimo"]}]},
            {"id": "s5", "r": [18, 10], "text": "Era tardi.", "translation": "It was late.",
             "tokens": [{"t": "Era", "r": [0, 3], "lemmaID": "it:essere:v", "form": "ind.impf.3s"}, {"t": "tardi", "r": [4, 5]}]}]}
        ]}
        """
        text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
    }

    /// As the content build stores it for a reference page (tools/maestro_content/reference.py).
    @Test func aWordIsLookedUpOnlyWhenTheAnalysisSaysWhatItIs() throws {
        let json = """
        {"id":"","r":[0,17],"text":"Ti rufe Bobi an, .","translation":"","tokens":[
          {"t":"Ti","r":[0,2],"pos":"PRON","lemmaID":"it:tu:pron"},{"t":"rufe","r":[3,4],"pos":"VERB"},
          {"t":"Bobi","r":[8,4],"pos":"PROPN"},{"t":"an","r":[13,2],"pos":"ADP"},{"t":",","r":[15,1],"pos":"PUNCT"}],
         "units":[{"tokens":[1,3],"surface":"rufe … an","lemmaID":"de:anrufen:v"}]}
        """
        let sentence = try JSONDecoder().decode(Sentence.self, from: Data(json.utf8))
        #expect(sentence.analyzedTokenIndex(at: 0) == 0)
        #expect(sentence.analyzedTokenIndex(at: 13) == 3, "a separable verb's particle has its unit")
        #expect(sentence.analyzedTokenIndex(at: 8) == nil, "the dictionary is asked for it")
        #expect(sentence.analyzedTokenIndex(at: 15) == nil && sentence.analyzedTokenIndex(at: 40) == nil)
    }

    @Test func aTenseIsFoundByItsForms() {
        let found = text.examples(ofTopic: "imperfetto", forms: ["ind.impf"])
        #expect(found.map(\.sentence.id) == ["s5"])
        #expect(found.first?.ranges == [UTF16Range(start: 0, length: 3)] && found.first?.textTitle == "Al bar")
    }

    @Test func aWordIsFoundInAnyFormOrInOne() {
        #expect(text.examples(ofLemma: "it:essere:v").map(\.sentence.id) == ["s5"])
        #expect(text.examples(ofLemma: "it:essere:v", form: "ind.impf.3s").first?.ranges == [UTF16Range(start: 0, length: 3)])
        #expect(text.examples(ofLemma: "it:essere:v", form: "ind.pres.3s").isEmpty)
        #expect(text.examples(ofLemma: "it:casa:n").isEmpty)
    }

    @Test func theVerbsWorthALookComeFirst() throws {
        let json = """
        {"id": "t", "title": "T", "level": "A2", "collection": "c", "questions": [], "blocks": [{"type": "prose", "text": "", "sentences": [
          {"id": "s1", "r": [0, 14], "text": "Vado e guardo.", "translation": "",
           "tokens": [{"t": "Vado", "r": [0, 4], "lemmaID": "it:andare:v", "form": "ind.pres.1s"},
                      {"t": "guardo", "r": [7, 6], "lemmaID": "it:guardare:v", "form": "ind.pres.1s"}]},
          {"id": "s2", "r": [15, 25], "text": "Siamo andati via. Pioveva.", "translation": "",
           "tokens": [{"t": "Siamo", "r": [0, 5], "lemmaID": "it:essere:v", "form": "ind.pres.1p"},
                      {"t": "andati", "r": [6, 6], "lemmaID": "it:andare:v", "form": "part.pass"},
                      {"t": "Pioveva", "r": [18, 7], "lemmaID": "it:piovere:v", "form": "ind.impf.3s"}],
           "units": [{"tokens": [0, 1], "surface": "Siamo andati", "lemmaID": "it:andare:v", "form": "ind.pp.1p"}]}]}]}
        """
        let text = try JSONDecoder().decode(ReadingText.self, from: Data(json.utf8))
        let verbs = text.verbExamples(tenses: ["ind.impf"])
        #expect(verbs.map(\.lemmaID) == ["it:piovere:v", "it:andare:v", "it:guardare:v"])
        #expect(verbs.map(\.form) == ["ind.impf.3s", "ind.pp.1p", "ind.pres.1s"])
        #expect(verbs[1].example.ranges.count == 2 && verbs[1].example.sentence.id == "s2")
    }

    @Test func anAuxiliaryIsNotAPresent() {
        #expect(text.examples(ofTopic: "presente-indicativo", forms: ["ind.pres"]).map(\.sentence.id) == ["s1"])
        let compound = text.examples(ofTopic: "passato-prossimo", forms: ["ind.pp"])
        #expect(compound.map(\.sentence.id) == ["s4"] && compound.first?.ranges.count == 2)
        #expect(compound.first?.snippet == "siamo andati")
    }

    /// A sentence that uses the topic twice shows one of them in a list: "alle", not "alle dal".
    @Test func aSnippetIsOneUse() throws {
        let json = """
        {"id": "s", "r": [0, 18], "text": "Alle tre dal nonno", "translation": "",
         "tokens": [{"t": "Alle", "r": [0, 4], "grammar": ["prep"]}, {"t": "tre", "r": [5, 3]}, {"t": "dal", "r": [9, 3], "grammar": ["prep"]}]}
        """
        let sentence = try JSONDecoder().decode(Sentence.self, from: Data(json.utf8))
        let example = TextExample(textID: "t", textTitle: "T", sentence: sentence, ranges: sentence.ranges(ofTopic: "prep", forms: []))
        #expect(example.ranges.count == 2)
        #expect(example.snippet == "alle")
    }

    @Test func taggedWordsCount() {
        #expect(text.examples(ofTopic: "place", forms: []).first?.ranges == [UTF16Range(start: 13, length: 3)])
        #expect(text.examples(ofTopic: "articles", forms: []).isEmpty)
    }

    @Test func functionsAndWhatFollowsThem() {
        #expect(text.examples(ofFunction: "order").map(\.sentence.id) == ["s2"])
        #expect(text.functions(after: "order") == ["give-something"])
        #expect(text.functions(after: "give-something").isEmpty)
        #expect(text.lineBefore("s2")?.speaker == "Barista")
        #expect(text.lineBefore("s1") == nil && text.lineBefore("s4") == nil)
    }

    @Test func theFormOfACompoundTense() {
        #expect(text.sentence("s4")?.formTag(at: UTF16Range(start: 0, length: 5)) == "ind.pp.1p+e")
        #expect(text.sentence("s5")?.formTag(at: UTF16Range(start: 0, length: 3)) == "ind.impf.3s")
        #expect(text.sentence("s5")?.formTag(at: UTF16Range(start: 0, length: 2)) == nil)
    }
}
