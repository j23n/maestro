import SwiftData
import SwiftUI
import PackKit
import PracticeKit

/// On a Reference page, the learner's own sentences that led to it (HANDOFF.md 3.3), each with "Got it".
struct RevisitPanels: View {
    /// Whether a page is this one.
    let isHere: @MainActor (ReferencePage) -> Bool

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Query private var drillLogs: [DrillLog]
    @Query private var dismissals: [RevisitDismissal]

    init(isHere: @escaping @MainActor (ReferencePage) -> Bool) { self.isHere = isHere }

    private var store: RememberStore { RememberStore(context: context, prefs: prefs, content: model.content) }

    private var items: [RevisitItem] {
        _ = (drillLogs.count, dismissals.map(\.at))
        return store.revisitItems(language: model.language) { model.text($0) }.filter { isHere($0.page) }
    }

    var body: some View {
        ForEach(items) { item in
            RevisitPanel(item: item) {
                withAnimation { store.dismissRevisit(item.page) }
            }
        }
    }
}

private struct RevisitPanel: View {
    let item: RevisitItem
    let gotIt: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("You \(item.reason(here: true))").font(.footnote.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let line = item.lineBefore {
                // A phrase is an answer: the line it answers comes first.
                VStack(alignment: .leading, spacing: 2) {
                    if let speaker = line.speaker {
                        Text(target: speaker).font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(line.sentences) { sentence in
                        ExampleText(example: TextExample(textID: item.example.textID, textTitle: item.example.textTitle,
                                                         sentence: sentence, ranges: []))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ExampleText(example: item.example)
                Text(item.example.sentence.translation).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack {
                NavigationLink(value: Route.text(item.example.textID)) {
                    Text("Open \(Text(target: item.example.textTitle))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.accent)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 12)
                Button(action: gotIt) {
                    Text("Got it")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .foregroundStyle(Theme.ink)
                        .background(Capsule().fill(Theme.background))
                        .overlay(Capsule().stroke(Theme.borderControl))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Takes this off To revisit")
                .accessibilityIdentifier("reference.gotIt")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    }
}
