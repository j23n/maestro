import SwiftUI
import LanguageCore
import PackKit
import PracticeKit

/// The end of Practise (HANDOFF.md 3.9): the parts, with the help each took, and what to keep in Remember.
/// No score.
struct PracticeDoneView: View {
    let text: ReadingText
    let run: PracticeRun
    /// By drill ID, for the drills done since Practise was opened.
    let outcomes: [String: Outcome]
    let close: () -> Void
    let again: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.collectionColors) private var colors

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Practice done").font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("practice.summary")
                VStack(spacing: 0) {
                    ForEach(run.sections) { partRow($0) }
                }
                let suggestions = PracticeSummary.keepSuggestions(run.sections.flatMap(\.drills), outcomes: outcomes, text: text)
                if !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Keep for later?").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(suggestions) { keepRow($0) }
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button("Done", action: close)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("practice.done")
                Button("Practise again, every drill", action: again)
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("practice.again")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
        }
    }

    // MARK: Parts

    private func partRow(_ section: PracticeSection) -> some View {
        let isSkipped = run.skipped.contains(section.part)
        return HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(colors.text)
                .opacity(isSkipped ? 0 : 1)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(section.part.title).font(.body.weight(.semibold))
            Spacer(minLength: 8)
            if let note = isSkipped ? "skipped" : help(section.drills) {
                Text(note).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 44)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isSkipped ? "" : "Done")
    }

    /// The help a part's drills took: "one hint", "2 answers shown"; nil for none.
    private func help(_ drills: [Drill]) -> String? {
        let hints = drills.filter { outcomes[$0.id] == .afterHint }.count
        let shown = drills.filter { outcomes[$0.id] == .shown }.count
        let notes: [String?] = [
            hints == 0 ? nil : hints == 1 ? "one hint" : "\(hints) hints",
            shown == 0 ? nil : shown == 1 ? "one answer shown" : "\(shown) answers shown",
        ]
        let taken = notes.compactMap { $0 }
        return taken.isEmpty ? nil : taken.joined(separator: ", ")
    }

    // MARK: Keep

    private func keepRow(_ suggestion: KeepSuggestion) -> some View {
        var item = rememberItem(suggestion)
        if let sentence = text.sentence(suggestion.drill.sentence) {
            item = item.inSentence(textID: text.id, sentenceID: sentence.id, text: sentence.text,
                                   translation: sentence.translation, ranges: suggestion.range.map { [$0] } ?? [])
        }
        let words = item.rowText(model: model)
        let reason = outcomes[suggestion.drill.id] == .shown ? "answer shown" : "needed a hint"
        // A grammar card's detail is a paragraph; what it needed says more here.
        let detail = item.kind == .grammar ? reason : words.detail ?? reason
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if item.kind == .grammar {
                    Text(words.title).font(.body.weight(.semibold))
                } else {
                    Text(target: item.surface).font(.system(.body, design: .serif).weight(.semibold))
                }
                Text("\(item.kind.label), \(detail)").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            RememberButton(item: item, title: item.kind == .grammar ? words.title : item.surface)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private func rememberItem(_ suggestion: KeepSuggestion) -> RememberItem {
        switch suggestion.item {
        case .grammar(let topic): .grammar(topic, surface: model.grammarTitle(topic))
        case .word(let lemmaID, let senseID, let surface): .word(lemmaID: lemmaID, senseID: senseID, surface: surface)
        case .verbForm(let lemmaID, let formTag, let surface): .verbForm(lemmaID: lemmaID, formTag: formTag, surface: surface)
        }
    }
}
