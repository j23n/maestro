import SwiftData
import SwiftUI
import GrammarKit
import LanguageCore
import LexiconKit
import PackKit
import PracticeKit

/// A grammar page (HANDOFF.md 3.3): the learner's own sentence that led here, when it's used, how it's
/// formed, irregulars, examples from their texts, and Remember. Every word of an example opens help.
struct GrammarTopicView: View {
    let topicID: String
    @Environment(AppModel.self) private var model
    @Environment(\.practiceFonts) private var fonts
    @Query private var progress: [TextProgress]

    init(topicID: String) { self.topicID = topicID }

    var body: some View {
        if let topic = model.grammarTopic(topicID) {
            let examples = model.examples(ofTopic: topicID, read: progress.readTextIDs(in: model.language))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        LevelTag(level: topic.level)
                        SectionLabel("Grammar")
                        Spacer()
                        RememberButton(item: rememberItem(topic, example: examples.first), title: topic.title)
                    }
                    Text(topic.title).font(.display(.largeTitle))
                        .accessibilityAddTraits(.isHeader)
                    Text(markdown: topic.summary).font(fonts.text()).foregroundStyle(Theme.secondary)
                    RevisitPanels { $0 == .grammar(topicID) }
                    ForEach(Array(MarkdownBlock.parse(topic.body).enumerated()), id: \.offset) { _, block in
                        MarkdownBlockView(block: block)
                    }
                    if !examples.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            SectionTitle("In your texts").padding(.top, 12)
                            ForEach(examples) { TextExampleRow(example: $0) }
                        }
                    }
                }
                .font(fonts.text())
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .accessibilityIdentifier("grammar")
            .wordHelp()
            .navigationTitle(topic.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        } else {
            EmptyState(title: "Topic not found", message: topicID, systemImage: "text.book.closed")
        }
    }

    private func rememberItem(_ topic: GrammarTopicRow, example: TextExample?) -> RememberItem {
        let item = RememberItem.grammar(topic.id, surface: topic.title)
        guard let example else { return item }
        return item.inSentence(textID: example.textID, sentenceID: example.sentence.id, text: example.sentence.text,
                               translation: example.sentence.translation, ranges: example.ranges)
    }
}

struct MarkdownBlockView: View {
    let block: MarkdownBlock
    /// Larger where Practise shows the page.
    @Environment(\.practiceFonts) private var fonts

    var body: some View {
        switch block {
        case .heading(let title):
            SectionTitle(title).padding(.top, 12)
        case .paragraph(let text):
            segments(text)
        case .list(let items):
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Theme.secondary)
                        segments(item)
                    }
                }
            }
        case .table(let header, let rows):
            // The table at its natural width when it fits, else scrolled sideways.
            ViewThatFits(in: .horizontal) {
                table(header, rows)
                ScrollView(.horizontal, showsIndicators: false) { table(header, rows) }
            }
        }
    }

    /// Prose, with each full-sentence example on lines of its own above its English. A table sets its examples
    /// in `exampleFont`.
    private func segments(_ markdown: String, exampleFont: Font? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(GrammarSegment.split(markdown).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let text):
                    ReferenceText(markdown: text)
                case .example(let sentence, let english):
                    VStack(alignment: .leading, spacing: 2) {
                        ReferenceText(markdown: sentence, english: english)
                            .font(exampleFont ?? fonts.answer)
                            .foregroundStyle(Theme.ink)
                        Text(english).font(fonts.label()).foregroundStyle(Theme.secondary)
                    }
                    .padding(.bottom, 2)
                }
            }
        }
    }

    /// A cell with an example or a form in italics opens help like prose does.
    @ViewBuilder private func cellContent(_ cell: String) -> some View {
        if cell.contains("*") {
            segments(cell, exampleFont: fonts.line)
        } else {
            Text(markdown: cell)
        }
    }

    private func table(_ header: [String], _ rows: [[String]]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                    Text(markdown: cell).font(fonts.smallLabel).foregroundStyle(Theme.secondary)
                        .padding(.vertical, 6)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { i, cell in
                        cellContent(cell)
                            .font(i == 0 ? fonts.smallLabel : fonts.line)
                            .foregroundStyle(i == 0 ? Theme.secondary : Theme.ink)
                            .fixedSize()
                            .padding(.vertical, 8)
                    }
                }
            }
        }
    }
}
