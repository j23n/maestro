import SwiftData
import SwiftUI
import LexiconKit
import PackKit
import PracticeKit

/// A useful-phrases page (HANDOFF.md 3.3): a communicative function, ways to say it, how the learner's texts
/// say it, and what people say next in them.
struct PhraseFunctionView: View {
    let functionID: String
    @Environment(AppModel.self) private var model
    @Query private var progress: [TextProgress]
    @State private var following: [PhraseFunction] = []

    init(functionID: String) { self.functionID = functionID }

    var body: some View {
        if let function = model.phraseFunction(functionID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header(function)
                    RevisitPanels { $0 == .function(functionID) }
                    ways(function)
                    inTexts
                    next
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .wordHelp()
            .task(id: functionID) { following = await model.functions(after: functionID) }
            .navigationTitle(function.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        } else {
            EmptyState(title: "Page not found", message: functionID, systemImage: "text.bubble")
        }
    }

    private func header(_ function: PhraseFunction) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                LevelTag(level: function.level)
                SectionLabel("Useful phrases")
            }
            Text(function.name).font(.display(.largeTitle))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func ways(_ function: PhraseFunction) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Ways to say it")
            ForEach(function.phrases, id: \.self) { phrase in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        ReferenceText(markdown: phrase.text, english: phrase.english)
                            .font(.reading(.title3))
                        Text(phrase.english).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        model.speech.say(phrase.text)
                    } label: {
                        Image(systemName: "speaker.wave.2.fill").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Play \(Text(target: phrase.text))"))
                }
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            }
        }
    }

    @ViewBuilder private var inTexts: some View {
        let examples = model.examples(ofFunction: functionID, read: progress.readTextIDs(in: model.language))
        if !examples.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("In your texts")
                ForEach(examples) { example in
                    let item = RememberItem.phrase(functionID: functionID, sentenceID: example.sentence.id,
                                                   surface: example.sentence.text)
                        .inSentence(textID: example.textID, sentenceID: example.sentence.id,
                                    text: example.sentence.text, translation: example.sentence.translation,
                                    ranges: example.ranges.isEmpty ? [example.sentence.r] : example.ranges)
                    HStack(alignment: .top, spacing: 8) {
                        TextExampleRow(example: example, speaker: speaker(of: example))
                        RememberButton(item: item, title: example.sentence.text)
                    }
                }
            }
        }
    }

    @ViewBuilder private var next: some View {
        if !following.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("What comes next")
                ForEach(following) { function in
                    NavigationLink(value: Route.phrase(function.id)) {
                        HStack {
                            PhraseRow(function: function)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.secondary)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                }
            }
        }
    }

    private func speaker(of example: TextExample) -> String? {
        model.text(example.textID)?.blocks.first { $0.sentences.contains { $0.id == example.sentence.id } }?.speaker
    }
}
