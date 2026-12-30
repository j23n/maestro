import SwiftUI
import SwiftData
import LanguageCore
import PackKit

/// Opens help for a tapped word; `selection` names the word, so its text can mark it.
struct OpenHelpAction {
    let action: @MainActor (_ help: HelpContent, _ selection: String) -> Void
    @MainActor func callAsFunction(_ help: HelpContent, selection: String) { action(help, selection) }
}

extension EnvironmentValues {
    @Entry var openHelp = OpenHelpAction { _, _ in }
    /// The word help is open for (`OpenHelpAction`).
    @Entry var helpSelection: String? = nil
}

extension View {
    /// Tap-for-help on a reference page's examples, in the reader's sheet or card (HANDOFF.md 3.3).
    func wordHelp() -> some View { modifier(WordHelp()) }
}

private struct WordHelp: ViewModifier {
    @State private var help: HelpContent?
    @State private var selection: String?
    @State private var isPresented = false
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content
            .environment(\.openHelp, OpenHelpAction { help, selection in
                self.help = help
                self.selection = selection
                isPresented = true
                let store = RememberStore(context: context, prefs: prefs, content: model.content)
                for item in help.items where item.kind == .word {
                    store.autoKeep(item)
                }
            })
            .environment(\.helpSelection, selection)
            .modifier(HelpPresentation(isPresented: $isPresented, help: help))
            .onChange(of: isPresented) { _, shown in
                if !shown {
                    selection = nil
                    help = nil
                }
            }
    }
}

extension TextExample {
    /// The sentence with its marked words in bold.
    var attributed: AttributedString {
        var a = AttributedString(target: sentence.text)
        for r in ranges {
            if let range = Range(NSRange(location: r.start, length: r.length), in: a) {
                a[range].inlinePresentationIntent = .stronglyEmphasized
            }
        }
        return a
    }
}

/// A text's sentence on a reference page: every word opens the help the reader has for it.
struct ExampleText: View {
    let example: TextExample
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.openHelp) private var openHelp
    @Environment(\.helpSelection) private var helpSelection
    /// Tells this sentence from the same one elsewhere on its page.
    @State private var id = UUID()

    var body: some View {
        linkedText
            .font(Theme.readingFont(size: 19 * prefs.textScale))
            .tint(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                if let k = WordLink.index(url), let text = model.text(example.textID), example.sentence.tokens.indices.contains(k) {
                    openHelp(HelpContent(textID: text.id, sentence: example.sentence, tokenIndex: k, content: model.content),
                             selection: selection(k))
                }
                return .handled
            })
    }

    private func selection(_ token: Int) -> String { "\(id)#\(token)" }

    private var linkedText: Text {
        var a = example.attributed
        var tapped: Range<AttributedString.Index>?
        for (k, token) in example.sentence.tokens.enumerated() where token.isWord {
            guard let range = Range(NSRange(location: token.r.start, length: token.r.length), in: a) else { continue }
            if helpSelection == selection(k) {
                a.highlight(range)
                tapped = range
            } else {
                a[range].link = WordLink.url(k)
            }
        }
        return Text(a, tapped: tapped)
    }
}

/// Inline Markdown of a reference page, whose words in the target language open help. The pages write those
/// in italics; in an example of its own (`english` given) every word is one, and its help comes from the
/// analysis the content build made of the sentence.
struct ReferenceText: View {
    let markdown: String
    var english: String? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.openHelp) private var openHelp
    @Environment(\.helpSelection) private var helpSelection
    /// Tells this text from another with the same words on its page.
    @State private var id = UUID()

    private struct Word {
        let text: String
        /// Character offsets in the whole text.
        let start: Int
        let end: Int
    }

    var body: some View {
        let plain = Self.parse(markdown)
        let words = tappableWords(in: plain)
        linkedText(plain, words)
            .tint(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                if let n = WordLink.index(url), words.indices.contains(n) { open(words[n], n, in: String(plain.characters)) }
                return .handled
            })
    }

    private static func parse(_ markdown: String) -> AttributedString {
        (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
    }

    private func tappableWords(in text: AttributedString) -> [Word] {
        text.runs.flatMap { run -> [Word] in
            guard english != nil || run.inlinePresentationIntent?.contains(.emphasized) == true else { return [] }
            let piece = String(text[run.range].characters)
            let start = text.characters.distance(from: text.startIndex, to: run.range.lowerBound)
            return piece.words.map { range in
                Word(text: String(piece[range]),
                     start: start + piece.distance(from: piece.startIndex, to: range.lowerBound),
                     end: start + piece.distance(from: piece.startIndex, to: range.upperBound))
            }
        }
    }

    private func linkedText(_ text: AttributedString, _ words: [Word]) -> Text {
        // Italics only tell which words are in the target language. The reading font would slant them in a table.
        var a = text.transformingAttributes(AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self) {
            $0.value = $0.value?.subtracting(.emphasized)
        }
        var tapped: Range<AttributedString.Index>?
        for (n, word) in words.enumerated() {
            let range = a.characters.index(a.startIndex, offsetBy: word.start)..<a.characters.index(a.startIndex, offsetBy: word.end)
            a[range].languageIdentifier = TargetLanguage.current.bcp47
            if helpSelection == selection(n) {
                a.highlight(range)
                tapped = range
            } else {
                a[range].link = WordLink.url(n)
            }
        }
        return Text(a, tapped: tapped)
    }

    private func selection(_ n: Int) -> String { "\(id)#\(n)" }

    private func open(_ word: Word, _ n: Int, in text: String) {
        let start = text.index(text.startIndex, offsetBy: word.start), end = text.index(text.startIndex, offsetBy: word.end)
        let range = UTF16Range(start: text.utf16Offset(of: start),
                               length: text.utf16Offset(of: end) - text.utf16Offset(of: start))
        let help = if english != nil, let sentence = model.referenceSentence(text),
                      let token = sentence.analyzedTokenIndex(at: range.start) {
            HelpContent(textID: "", sentence: sentence, tokenIndex: token, content: model.content)
        } else {
            HelpContent(word: word.text, in: english.map { (text: text, translation: $0, range: range) }, model: model)
        }
        openHelp(help, selection: selection(n))
    }
}

/// The links that make a text's words tappable: `maestro-word://w/<n>`.
enum WordLink {
    static func url(_ n: Int) -> URL? { URL(string: "maestro-word://w/\(n)") }

    static func index(_ url: URL) -> Int? {
        url.scheme == "maestro-word" ? Int(url.lastPathComponent) : nil
    }
}

/// A sentence from the learner's texts on a reference page: its translation, and a way to open its text.
struct TextExampleRow: View {
    let example: TextExample
    var speaker: String? = nil
    @Environment(\.linksToTexts) private var linksToTexts

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let speaker {
                Text(target: speaker).font(.ui(.footnote)).foregroundStyle(Theme.secondary)
            }
            ExampleText(example: example)
            Text(example.sentence.translation).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
            if linksToTexts {
                NavigationLink(value: Route.text(example.textID)) {
                    Text(target: example.textTitle)
                        .font(.ui(.footnote))
                        .foregroundStyle(Theme.ink)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(example.textTitle)")
            } else {
                Text(target: example.textTitle).font(.ui(.footnote)).foregroundStyle(Theme.secondary)
                    .padding(.bottom, 12)
            }
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}
