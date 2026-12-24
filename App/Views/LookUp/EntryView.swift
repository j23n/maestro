import SwiftUI
import LanguageCore
import LexiconKit
import PackKit

/// A dictionary entry (HANDOFF.md 3.2): headword with article, IPA, gender, plural, numbered
/// senses with examples, "In your texts", source credit.
struct EntryView: View {
    let lemmaID: String
    @Environment(AppModel.self) private var model
    @Environment(\.linksToTexts) private var linksToTexts

    var body: some View {
        if let entry = model.content?.entry(lemmaID) {
            PlainList {
                Section { header(entry) }
                    .listRowSeparator(.hidden)
                LabeledSection("Meanings") {
                    ForEach(Array(entry.senses.filter { !$0.retired }.enumerated()), id: \.element.id) { n, sense in
                        senseRow(n + 1, sense, entry: entry)
                    }
                }
                let texts = linksToTexts ? inYourTexts(entry) : []
                if !texts.isEmpty {
                    LabeledSection("In your texts") {
                        ForEach(texts) { t in
                            NavigationLink(value: Route.page(t.id)) {
                                HStack {
                                    Text(target: t.text.title).font(.ui(.body))
                                    Spacer()
                                    LevelTag(level: t.level)
                                }
                            }
                        }
                    }
                }
                Section {
                    Text("Entry from Wiktionary, CC BY-SA. Inflections also from Morph-it!.")
                        .font(.ui(.footnote))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .navigationTitle(entry.headword)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        } else {
            EmptyState(title: "Not in this dictionary", message: LemmaID.headword(of: lemmaID), systemImage: "questionmark.circle")
        }
    }

    private func header(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(target: entry.headwordWithArticle)
                    .font(.reading(.largeTitle, .semibold))
                Spacer(minLength: 8)
                if let first = entry.senses.first(where: { !$0.retired }) {
                    RememberButton(item: wordItem(first, entry: entry), title: entry.headword)
                }
            }
            HStack(spacing: 8) {
                if let ipa = entry.ipa?.trimmingCharacters(in: CharacterSet(charactersIn: "/[] ")), !ipa.isEmpty {
                    Text("/\(ipa)/").foregroundStyle(Theme.secondary)
                }
                Tag(text: [PartOfSpeech.label(entry.pos), entry.genderLabel].compactMap { $0 }.joined(separator: " · "),
                    colors: Theme.tag)
                if let plural = entry.plural, !plural.isEmpty {
                    HStack(spacing: 4) {
                        Text("plural").foregroundStyle(Theme.secondary)
                        Text(target: plural)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    model.speech.say(entry.headword)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(RoundButtonStyle())
                .accessibilityLabel("Play \(entry.headword)")
            }
            .font(.ui(.subheadline))
            if entry.pos == "v" {
                NavigationLink(value: Route.verb(lemmaID: entry.id, formTag: nil)) {
                    Label {
                        // On the Mac, the list's font doesn't reach the text inside a link.
                        Text("Conjugation").font(.ui(.body))
                    } icon: {
                        Image(systemName: "tablecells")
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
    }

    private func senseRow(_ number: Int, _ sense: Sense, entry: Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(sense.gloss).font(.ui(.body, .semibold))
                ForEach(sense.examples.prefix(2), id: \.italian) { ex in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(target: ex.italian).font(.reading(.body)).italic()
                        if let en = ex.english { Text(en).font(.ui(.subheadline)).foregroundStyle(Theme.secondary) }
                    }
                }
            }
            Spacer(minLength: 8)
            if number > 1 {
                RememberButton(item: wordItem(sense, entry: entry), title: "\(entry.headword), \(sense.gloss)")
            }
        }
        .padding(.vertical, 4)
        .listRowSeparator(.hidden)
    }

    private func wordItem(_ sense: Sense, entry: Entry) -> RememberItem {
        let item = RememberItem.word(lemmaID: entry.id, senseID: sense.id, surface: entry.headword)
        if let ex = sense.examples.first {
            return item.inSentence(textID: "", sentenceID: "", text: ex.italian, translation: ex.english ?? "", ranges: [])
        }
        return item
    }

    private func inYourTexts(_ entry: Entry) -> [PackText] {
        model.library.texts(using: entry.id).prefix(8).compactMap { model.library.entry(for: $0) }
    }
}
