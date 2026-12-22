import Foundation
import LanguageCore
import NaturalLanguage

/// What part of speech a word is in its sentence, for lines no pack has analyzed (HANDOFF.md 3.12).
enum WordTagger {
    /// The dictionary's parts of speech the word can have there; empty when the tagger can't say.
    static func pos(of word: Range<String.Index>, in line: String, language: Language) -> Set<String> {
        let tagger = NLTagger(tagSchemes: [.nameTypeOrLexicalClass])
        tagger.string = line
        tagger.setLanguage(language == .de ? .german : .italian, range: line.startIndex..<line.endIndex)
        guard let tag = tagger.tag(at: word.lowerBound, unit: .word, scheme: .nameTypeOrLexicalClass).0 else { return [] }
        return switch tag {
        case .personalName, .placeName, .organizationName: ["propn"]
        case .noun: ["n"]
        case .verb: ["v"]
        case .adjective: ["adj"]
        case .adverb: ["adv"]
        case .pronoun: ["pron"]
        case .determiner: ["art", "det"]
        case .preposition: ["prep"]
        case .conjunction: ["conj"]
        case .number: ["num"]
        case .interjection: ["intj"]
        default: []
        }
    }
}
