import SwiftUI
import LexiconKit
import PackKit

/// What a text uses (HANDOFF.md 3.3): its grammar, verbs and useful phrases, each in the text's own sentence and
/// leading to its page.
struct TextReferencesView: View {
    let textID: String
    @Environment(AppModel.self) private var model
    /// The sections that show every row.
    @State private var open: Set<String> = []

    private static let limit = 6

    var body: some View {
        if let entry = model.library.entry(for: textID) {
            let uses = model.uses(in: textID)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header(entry)
                    section("Grammar", uses.topics) { topic in
                        UseRow(route: .grammar(topic.id), name: Text(topic.topic.title), example: topic.example)
                    }
                    section("Verbs", uses.verbs) { verb in
                        UseRow(route: verb.route, name: Text(target: verb.lemma.headword).font(.reading(.body, .semibold)),
                               detail: verb.lemma.firstGloss, example: verb.use.example)
                    }
                    section("Useful phrases", uses.functions) { phrase in
                        UseRow(route: .phrase(phrase.id), name: Text(phrase.function.name), example: phrase.example)
                    }
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .accessibilityIdentifier("textReferences")
            .navigationTitle(entry.text.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        } else {
            EmptyState(title: "Text not available", message: "This text isn't in the packs on this device.",
                       systemImage: "doc.questionmark")
        }
    }

    private func header(_ entry: PackText) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextArt(entry: entry, size: 52, limit: 3).accessibilityHidden(true)
            Text(target: entry.text.title).font(.display(.largeTitle)).accessibilityAddTraits(.isHeader)
            Text("What this text uses, in its own sentences").font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
            NavigationLink(value: Route.text(textID)) {
                Text("Open the text")
                    .font(.ui(.body, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("textReferences.open")
        }
    }

    @ViewBuilder private func section<Item: Identifiable>(_ title: String, _ items: [Item],
                                                          row: @escaping (Item) -> UseRow) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title)
                VStack(spacing: 0) {
                    ForEach(open.contains(title) ? items : Array(items.prefix(Self.limit))) { row($0) }
                }
                if items.count > Self.limit && !open.contains(title) {
                    Button("All \(items.count)") { open.insert(title) }
                        .buttonStyle(.plain)
                        .font(.ui(.subheadline, .semibold))
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .accessibilityLabel("\(title), all \(items.count)")
                }
            }
        }
    }
}

/// A page's name beside the sentence that uses it, or over it where there's no room.
private struct UseRow: View {
    let route: Route
    let name: Text
    var detail = ""
    let example: TextExample

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        title.frame(width: 190, alignment: .leading)
                        sentence.frame(minWidth: 260, idealWidth: 260, maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        title
                        sentence
                    }
                }
                Spacer(minLength: 0)
                RowChevron()
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 1) {
            name.fontWeight(.semibold).foregroundStyle(Theme.ink)
            if !detail.isEmpty { Text(detail).font(.ui(.subheadline)).foregroundStyle(Theme.secondary).lineLimit(1) }
        }
    }

    private var sentence: some View {
        Text(example.attributed).font(.reading(.body)).foregroundStyle(Theme.ink)
    }
}

/// A page's name over the sentence that uses it, for Look up's list.
struct UseText: View {
    let name: Text
    let example: TextExample

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            name.fontWeight(.semibold).foregroundStyle(Theme.ink)
            Text(example.attributed).font(.reading(.body)).foregroundStyle(Theme.secondary)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
