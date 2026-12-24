import LanguageCore

/// Small words the dictionary alone reads wrongly. Its Italian entries lack most articulated prepositions
/// (nella, dell') and take others for nouns (agli for aglio), and the most frequent entry that shares a
/// small word's spelling is often a verb (di for dovere, con for come). The pack build has
/// tables of its own for the texts (tools/maestro_content/packs.py and packs_de.py), which also carry what
/// its linker needs; these serve text no pack holds.
enum FunctionWords {
    /// An entry by its headword and part of speech.
    struct Entry: Hashable {
        let headword: String
        let pos: String
    }

    /// The preposition and the article in an Italian articulated preposition: nella is in + la.
    static func contraction(_ word: String) -> [String]? { contractions[word] }

    private static let contractions: [String: [String]] = {
        var out: [String: [String]] = [:]
        for (preposition, stem) in [("a", "a"), ("da", "da"), ("di", "de"), ("in", "ne"), ("su", "su")] {
            out[stem + "l"] = [preposition, "il"]
            out[stem + "i"] = [preposition, "i"]
            out[stem + "gli"] = [preposition, "gli"]
            for article in ["lo", "la", "le", "l'"] { out[stem + "l" + article] = [preposition, article] }
        }
        out["col"] = ["con", "il"]
        out["coi"] = ["con", "i"]
        return out
    }()

    /// What a word means, where its entry's first sense describes a use or is too narrow: di "used to indicate
    /// possession", Bild "digital photograph". The pack build has the like for the texts (`PLAIN_GLOSS` in
    /// packs_it.py and packs_de.py).
    static let plainGlosses = [
        "it:a:prep": "to; at, in", "it:di:prep": "of; from", "it:da:prep": "from; by; at or to someone's place",
        "it:essere:v": "to be", "it:ecco:adv": "here is, here are", "it:cugino:n": "cousin",
        "de:sein:v": "to be", "de:ob:conj": "if, whether", "de:Bild:n": "picture",
    ]

    /// The entry a small word nearly always is in running text.
    static func usual(_ word: String, in language: Language) -> Entry? {
        (language == .de ? german : italian)[word]
    }

    private static func table(_ groups: [(headword: String, pos: String, forms: [String])]) -> [String: Entry] {
        var out: [String: Entry] = [:]
        for group in groups {
            for form in group.forms { out[form] = Entry(headword: group.headword, pos: group.pos) }
        }
        return out
    }

    private static func same(_ pos: String, _ words: [String]) -> [(headword: String, pos: String, forms: [String])] {
        words.map { ($0, pos, [$0]) }
    }

    private static let italian = table(
        same("prep", ["da", "in", "con", "su", "per", "tra", "fra"])
            + same("conj", ["o", "ma", "che", "se", "perché", "quando", "mentre"])
            + same("adv", ["come", "non"])
            + same("pron", ["io", "tu", "lui", "lei", "noi", "voi", "chi", "mi", "te", "si", "vi", "ne"])
            + [
                ("il", "art", ["il", "lo", "la", "l'", "i", "gli", "le"]),
                ("uno", "art", ["un", "uno", "una", "un'"]),
                ("tu", "pron", ["ti"]),
                ("di", "prep", ["di", "d'"]),
                ("a", "prep", ["a", "ad"]),
                ("e", "conj", ["e", "ed"]),
                ("ci", "pron", ["ci", "c'"]),
                ("essere", "v", ["è", "sono"]),
            ])

    private static let german = table(
        same("prep", ["an", "auf", "aus", "bei", "für", "in", "mit", "nach", "von", "vor", "zu"])
            + same("conj", ["und", "oder", "aber", "dass", "weil", "wenn"])
            + same("adv", ["ja", "nein", "nicht", "auch", "so"])
            + same("pron", ["es", "was", "wer"])
            + [
                // The dictionary lists every form of every personal pronoun under each of them.
                ("ich", "pron", ["ich", "mich", "mir"]),
                ("du", "pron", ["du", "dich", "dir"]),
                ("er", "pron", ["er", "ihn", "ihm"]),
                ("sie", "pron", ["sie", "ihnen"]),
                ("wir", "pron", ["wir", "uns"]),
                ("ihr", "pron", ["ihr", "euch"]),
                ("der", "art", ["der", "die", "das", "den", "dem", "des"]),
                ("ein", "art", ["ein", "eine", "einen", "einem", "einer", "eines"]),
            ])
}
