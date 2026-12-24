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
    @Environment(\.dynamicTypeSize) private var typeSize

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
            // The table at its natural width when it fits. Else a few columns wrap their text, and more of them,
            // or large type, scroll sideways. The wrapping table never counts as fitting, so it must come last.
            ViewThatFits(in: .horizontal) {
                table(header, rows)
                if header.count <= 3 && !typeSize.isAccessibilitySize {
                    table(header, rows, wraps: true)
                } else {
                    SidewaysScroll { table(header, rows) }
                }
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

    /// A row's cells line up on their first line. An empty cell has no line, and would push the others out of the row.
    private func rowAlignment(_ cells: [String]) -> VerticalAlignment {
        cells.contains("") ? .center : .firstTextBaseline
    }

    private func table(_ header: [String], _ rows: [[String]], wraps: Bool = false) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 0) {
            GridRow(alignment: rowAlignment(header)) {
                ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                    Text(markdown: cell).font(fonts.smallLabel).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: !wraps, vertical: true)
                        .padding(.vertical, 6)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow(alignment: rowAlignment(row)) {
                    ForEach(Array(row.enumerated()), id: \.offset) { i, cell in
                        cellContent(cell)
                            .font(i == 0 ? fonts.smallLabel : fonts.line)
                            .foregroundStyle(i == 0 ? Theme.secondary : Theme.ink)
                            .fixedSize(horizontal: !wraps, vertical: true)
                            .padding(.vertical, 8)
                    }
                }
            }
        }
    }
}

/// Content wider than its page, scrolled sideways. An edge fades while more lies beyond it.
private struct SidewaysScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var hidden = HiddenEdges()

    private struct HiddenEdges: Equatable {
        var leading = false
        var trailing = false
    }

    var body: some View {
        ScrollView(.horizontal) { content }
            .scrollIndicatorsFlash(onAppear: true)
            .onScrollGeometryChange(for: HiddenEdges.self) { geo in
                HiddenEdges(leading: geo.visibleRect.minX > 1, trailing: geo.visibleRect.maxX < geo.contentSize.width - 1)
            } action: { _, new in
                hidden = new
            }
            .mask {
                HStack(spacing: 0) {
                    fade(from: .leading).frame(width: hidden.leading ? 36 : 0)
                    Color.black
                    fade(from: .trailing).frame(width: hidden.trailing ? 36 : 0)
                }
            }
    }

    private func fade(from edge: UnitPoint) -> LinearGradient {
        LinearGradient(colors: [.clear, .black], startPoint: edge, endPoint: edge == .leading ? .trailing : .leading)
    }
}
