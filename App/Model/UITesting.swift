#if DEBUG
import Foundation
import LanguageCore
import PackKit
import PracticeKit

/// Launch arguments the screenshot UI test (`make screenshots`) uses to open a screen directly,
/// instead of tapping its way there. Debug builds only.
///
/// - `-uiTab texts`: the tab to show (today, texts, remember, lookUp, and settings on the iPad).
/// - `-uiRoute entry:it:andare:v`: a screen to push on it (see `route(_:)`).
/// - `-uiQuery canti`: a search to type into Look up's field.
/// - `-uiToken auto` or `-uiToken 3/5`: in the reader, the token (sentence/token) to open help for.
/// - `-uiSeed`: keep a few items from a starter text, so Remember has cards, and need help with a few
///   drills of texts read a week ago, so Remember has something from practice and Today questions.
/// - `-uiSeedPractice`: only the drills of `-uiSeed`, so the review starts with them.
/// - `-uiReview`: open the Remember review.
/// - `-uiDark`: the Mac app in dark, whatever the system's appearance. The Simulator has its own switch.
/// - `-uiTalk`: Talk runs on a scripted stand-in for the cloud model, on any device.
enum UITestLaunch {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static func value(_ name: String) -> String? {
        guard let i = arguments.firstIndex(of: "-" + name), arguments.indices.contains(i + 1) else { return nil }
        return arguments[i + 1]
    }

    static var tab: AppTab? {
        switch value("uiTab") {
        case "today": .today
        case "texts": .texts
        case "remember": .remember
        case "lookUp": .lookUp
        case "settings": .settings
        default: nil
        }
    }

    static var route: Route? { value("uiRoute").flatMap(route) }
    static var query: String? { value("uiQuery") }
    static var seed: Bool { arguments.contains("-uiSeed") }
    static var seedPractice: Bool { seed || arguments.contains("-uiSeedPractice") }
    static var review: Bool { arguments.contains("-uiReview") }
    static var dark: Bool { arguments.contains("-uiDark") }
    static var talk: Bool { arguments.contains("-uiTalk") }

    /// "page:<id>", "text:<id>", "listen:<id>", "practice:<id>", "talk:<id>", "entry:<lemmaID>", "verb:<lemmaID>[@<formTag>]",
    /// "verbIndex", "grammar:<id>", "grammarIndex", "phrase:<id>", "phraseIndex", "cards:<kind>",
    /// "references:<id>", "reviewQuestions:<id>", "settings" or "whatsNew".
    static func route(_ string: String) -> Route? {
        let parts = string.split(separator: ":", maxSplits: 1).map(String.init)
        let arg = parts.count == 2 ? parts[1] : ""
        switch parts.first {
        case "page": return .page(arg)
        case "text": return .text(arg)
        case "listen": return .listen(arg)
        case "practice": return .practice(arg)
        case "talk": return .talk(arg)
        case "entry": return .entry(arg)
        case "verb":
            let verb = arg.split(separator: "@", maxSplits: 1).map(String.init)
            return .verb(lemmaID: verb[0], formTag: verb.count == 2 ? verb[1] : nil)
        case "verbIndex": return .verbIndex
        case "grammar": return .grammar(arg)
        case "grammarIndex": return .grammarIndex
        case "phrase": return .phrase(arg)
        case "phraseIndex": return .phraseIndex
        case "cards": return ItemKind(rawValue: arg).map(Route.cards)
        case "reviewQuestions": return .reviewQuestions(arg)
        case "references": return .references(arg)
        case "settings": return .settings
        case "whatsNew": return .whatsNew
        default: return nil
        }
    }

    /// The token to open help for: the one given, or with "auto" the first verb form with a known
    /// lemma (else the first linked word).
    static func token(in text: ReadingText) -> (sentence: Int, token: Int)? {
        guard let value = value("uiToken") else { return nil }
        let sentences = text.sentences
        if value != "auto" {
            let n = value.split(separator: "/").compactMap { Int($0) }
            return n.count == 2 ? (n[0], n[1]) : nil
        }
        for (si, sentence) in sentences.enumerated() {
            if let k = sentence.tokens.firstIndex(where: { $0.form != nil && $0.lemmaID != nil }) { return (si, k) }
        }
        for (si, sentence) in sentences.enumerated() {
            if let k = sentence.tokens.firstIndex(where: { $0.lemmaID != nil }) { return (si, k) }
        }
        return nil
    }

    /// Has read the texts a week ago, and needs help with one drill each on grammar, a verb and a phrase, days apart.
    @MainActor static func seedRevisit(_ store: RememberStore, model: AppModel) {
        var wanted: [(strand: Strand, outcome: Outcome, daysAgo: Double)] = [
            (.grammar, .afterHint, 2), (.verbs, .shown, 8), (.say, .afterHint, 1),
        ]
        for entry in model.library.entries {
            guard let text = model.text(entry.id) else { continue }
            store.updateProgress(textID: text.id, position: 1)
            store.progress(for: text.id)?.finishedAt = .now.addingTimeInterval(-7 * 24 * 60 * 60)
            for drill in text.practice {
                guard let sentence = text.sentence(drill.sentence), RevisitList.page(for: drill, sentence: sentence) != nil,
                      let i = wanted.firstIndex(where: { $0.strand == drill.strandKind }) else { continue }
                let miss = wanted.remove(at: i)
                store.recordDrill(textID: text.id, drill: drill, outcome: miss.outcome,
                                  at: .now.addingTimeInterval(-miss.daysAgo * 24 * 60 * 60))
            }
            if wanted.isEmpty { return }
        }
    }

    /// Keeps up to two items of each kind from the first starter text that has them.
    @MainActor static func seedRemember(_ store: RememberStore, model: AppModel) {
        var picked: [ItemKind: Int] = [:]
        var keys: Set<String> = []
        for entry in model.library.entries {
            guard let text = model.text(entry.id) else { continue }
            for sentence in text.sentences {
                for k in sentence.tokens.indices {
                    let help = HelpContent(textID: text.id, sentence: sentence, tokenIndex: k, content: model.content)
                    for item in help.items where (picked[item.kind] ?? 0) < 2 && !keys.contains(item.key) {
                        guard !store.isKept(item.key) else { continue }
                        store.toggle(item)
                        picked[item.kind, default: 0] += 1
                        keys.insert(item.key)
                    }
                    if picked.values.reduce(0, +) >= 6 { return }
                }
            }
        }
    }
}
#endif
