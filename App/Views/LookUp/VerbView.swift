import SwiftUI
import LanguageCore
import GrammarKit
import LexiconKit
import PracticeKit

/// A verb page (HANDOFF.md 3.3): badges, participle and gerund, the form the learner came from,
/// mood tabs and tense blocks, irregular forms in bold orange. Each tense links to the grammar topic that
/// says when to use it. Wide layouts show every mood at once.
struct VerbView: View {
    let lemmaID: String
    let highlightTag: String?

    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var mood: Mood = .ind

    /// The verb's language, which names its moods and tenses.
    private var language: Language { Language.of(id: lemmaID) ?? .it }

    /// The finite moods, each a section or a picker segment.
    private var moods: [Mood] { language == .de ? [.ind, .k1, .k2, .imp] : [.ind, .sub, .cond, .imp] }

    var body: some View {
        if let table = model.conjugator?.table(for: lemmaID), let entry = model.content?.entry(lemmaID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header(entry, table: table)
                    RevisitPanels(isHere: isThisVerb)
                    if let tag = highlightTag.flatMap(FormTag.init), let form = table.form(for: tag) ?? compoundForm(table, tag) {
                        banner(tag: tag, form: form, entry: entry)
                    }
                    if sizeClass == .regular {
                        ForEach(moods, id: \.self) { m in
                            moodSection(m, table: table)
                        }
                    } else {
                        Picker("Mood", selection: $mood) {
                            ForEach(moods, id: \.self) { m in Text(m.name(in: language).capitalized).tag(m) }
                        }
                        .pickerStyle(.segmented)
                        moodSection(mood, table: table, showTitle: false)
                    }
                }
                .padding(20)
                .frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .wordHelp()
            .navigationTitle(entry.headword)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .onAppear {
                if let tag = highlightTag.flatMap(FormTag.init), moods.contains(tag.mood) { mood = tag.mood }
            }
        } else {
            EmptyState(title: "No table for this verb", message: LemmaID.headword(of: lemmaID), systemImage: "tablecells")
        }
    }

    private func isThisVerb(_ page: ReferencePage) -> Bool {
        if case .verb(let lemma, _) = page { return lemma == lemmaID }
        return false
    }

    private func compoundForm(_ table: ConjugationTable, _ tag: FormTag) -> ConjugatedForm? {
        var plain = tag
        plain.auxiliary = nil
        return table.form(for: plain)
    }

    private func header(_ entry: Entry, table: ConjugationTable) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(target: entry.headword).font(.reading(.largeTitle, .semibold))
                Button {
                    model.speech.say(entry.headword)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(RoundButtonStyle())
                .accessibilityLabel("Play \(entry.headword)")
            }
            if let gloss = entry.senses.first(where: { !$0.retired })?.gloss {
                Text(gloss).font(.ui(.title3))
            }
            HStack(spacing: 6) {
                if table.isIrregular { Tag(text: "irregular", colors: Theme.irregularBadge) }
                if let aux = table.auxiliary {
                    Tag(text: aux == "both" ? (language == .de ? "haben or sein" : "essere or avere") : "with \(aux)",
                        colors: Theme.tag)
                }
                Tag(text: group(entry.headword), colors: Theme.tag)
            }
            HStack(spacing: 16) {
                if let p = table.participle { labeled(language == .de ? "Partizip II" : "participio", p) }
                if let g = table.gerund { labeled("gerundio", g) }
            }
            .padding(.top, 2)
            NavigationLink(value: Route.entry(entry.id)) {
                Label("In dictionary", systemImage: "character.book.closed")
            }
            .font(.ui(.subheadline))
            .buttonStyle(.plain)
        }
    }

    private func labeled(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.ui(.caption)).foregroundStyle(Theme.secondary)
            Text(target: value).font(.reading(.body))
        }
    }

    private func group(_ infinitive: String) -> String {
        if infinitive.hasSuffix("are") { return "-are" }
        if infinitive.hasSuffix("ere") || infinitive.hasSuffix("rre") { return "-ere" }
        if infinitive.hasSuffix("ire") { return "-ire" }
        return "verb"
    }

    private func banner(tag: FormTag, form: ConjugatedForm, entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(target: form.text).font(.reading(.title3, .semibold))
                    Text(tag.label(in: language)).font(.ui(.subheadline))
                }
                Spacer()
            }
            let item = RememberItem.verbForm(lemmaID: entry.id, formTag: tag.description, surface: form.text)
            let text = item.rowText(model: model)
            RememberRow(item: item, title: text.title, detail: text.detail)
        }
        .padding(12)
        .background(Theme.hint.background, in: RoundedRectangle(cornerRadius: 22))
    }

    private func moodSection(_ mood: Mood, table: ConjugationTable, showTitle: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if showTitle { SectionTitle(mood.name(in: language)) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .top)], alignment: .leading,
                      spacing: 12) {
                ForEach(table.blocks(for: mood)) { block in
                    TenseBlockView(block: block, highlight: highlightTag.flatMap(FormTag.init),
                                   topic: model.topic(teaching: block.mood, block.tense))
                }
            }
        }
    }
}

struct TenseBlockView: View {
    let block: TenseBlock
    let highlight: FormTag?
    /// The grammar page about the tense, if there is one.
    let topic: GrammarTopicRow?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(block.title.capitalized).font(.ui(.subheadline, .semibold))
                Spacer(minLength: 8)
                if let topic {
                    NavigationLink(value: Route.grammar(topic.id)) {
                        Text("When to use it")
                            .font(.ui(.footnote))
                            .foregroundStyle(Theme.ink)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("When to use it: \(topic.title)")
                }
            }
            .frame(minHeight: 28)
            ForEach(block.forms) { form in
                let isHighlighted = highlight.map { $0.mood == form.tag.mood && $0.tense == form.tag.tense && $0.person == form.tag.person } ?? false
                HStack(spacing: 8) {
                    Text(form.tag.person?.pronoun(in: block.language) ?? "")
                        .font(.ui(.footnote))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 58, alignment: .leading)
                    Text(target: form.text)
                        .font(.reading(.body).weight(form.isIrregular ? .bold : .regular))
                        .foregroundStyle(form.isIrregular ? Theme.irregularForm : Theme.ink)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(isHighlighted ? Theme.selectionFill : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityElement(children: .combine)
                .accessibilityHint(form.isIrregular ? "irregular" : "")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
    }
}
