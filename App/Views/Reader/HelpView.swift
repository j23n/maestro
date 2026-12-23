import SwiftUI
import LanguageCore
import PackKit

/// Tap-for-help (HANDOFF.md 3.1): in a sheet on the iPhone, on a card beside the word on the iPad
/// and the Mac (`HelpPresentation`).
struct HelpView: View {
    let help: HelpContent
    /// In a sheet with its own NavigationStack, rather than on the card.
    var inSheet = false
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @AccessibilityFocusState private var isWordFocused: Bool

    /// The sentence's translation shows on the card (iPad and Mac), not in the iPhone's sheet.
    private var showsTranslation: Bool { !inSheet && prefs.translationInHelp }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !help.splits.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(help.splits, id: \.self) { split in
                            Text(target: split).font(.reading(.body))
                        }
                    }
                }
                if let noteText {
                    HStack(alignment: .center, spacing: 14) {
                        MaestroMark(width: 46)
                        VStack(alignment: .leading, spacing: 4) {
                            if let first = help.grammarIDs.first {
                                Text(model.grammarTitle(first)).font(.ui(.subheadline, .semibold))
                            }
                            Text(markdown: noteText).font(.ui(.subheadline))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if showsTranslation, !help.sentenceTranslation.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel("Sentence")
                        Text(help.sentenceTranslation).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                    }
                }
                if !help.items.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(help.items) { item in
                            let text = item.rowText(model: model)
                            RememberRow(item: item, title: text.title, detail: text.detail)
                                .padding(.vertical, 6)
                                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                    }
                }
                otherReadings
                links
            }
            .padding(20)
        }
        .accessibilityIdentifier("help")
        // VoiceOver goes to a sheet by itself, but a card comes after the whole page.
        .task { if !inSheet { isWordFocused = true } }
        .modifier(SheetChrome(active: inSheet, title: help.surface, close: close))
    }

    private var noteText: String? {
        if let note = help.note { return note }
        if let first = help.grammarIDs.first { return model.grammarTopic(first)?.summary }
        return nil
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(target: help.surface)
                    .font(.reading(.title, .semibold))
                    .accessibilityFocused($isWordFocused)
                Button {
                    model.speech.say(help.surface)
                } label: {
                    Image(systemName: "play.fill")
                }
                .buttonStyle(RoundButtonStyle())
                .accessibilityLabel("Play \(help.surface)")
                Spacer()
                if !inSheet {
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close help")
                    .accessibilityIdentifier("closeHelp")
                }
            }
            if let gloss = help.gloss {
                Text(gloss).font(.ui(.title3))
            }
            if let headword = help.headword {
                Text("\(Text(target: headword).bold())\(help.analysis.map { " · \($0)" } ?? "")")
                    .font(.ui(.subheadline))
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    @ViewBuilder private var otherReadings: some View {
        if !help.otherReadings.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("It can also be")
                ForEach(help.otherReadings) { reading in
                    NavigationLink(value: Route.entry(reading.lemma.id)) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(Text(target: reading.lemma.headword).font(.reading(.body, .semibold)))  \(Text(reading.lemma.posLabel).font(.ui(.footnote)).foregroundStyle(Theme.secondary))")
                            Text(reading.lemma.firstGloss).font(.ui(.footnote)).foregroundStyle(Theme.secondary).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var links: some View {
        if let lemmaID = help.lemmaID, model.content?.lemma(lemmaID) != nil {
            VStack(alignment: .leading, spacing: 0) {
                Divider()
                if help.isVerb {
                    NavigationLink(value: Route.verb(lemmaID: lemmaID, formTag: help.formTag)) {
                        linkRow("Open \(LemmaID.headword(of: lemmaID))", systemImage: "tablecells")
                    }
                }
                NavigationLink(value: Route.entry(lemmaID)) {
                    linkRow("In dictionary", systemImage: "character.book.closed")
                }
                ForEach(help.grammarIDs, id: \.self) { g in
                    NavigationLink(value: Route.grammar(g)) {
                        linkRow(model.grammarTitle(g), systemImage: "text.book.closed")
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func linkRow(_ title: String, systemImage: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.secondary)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// The sheet's title and Done button. Beside the card, the page's title and toolbar stay.
private struct SheetChrome: ViewModifier {
    let active: Bool
    let title: String
    let close: () -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        if active {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done", action: close).accessibilityIdentifier("closeHelp")
                    }
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

extension Text {
    /// Inline Markdown (*italic*, **bold**), falling back to the plain string.
    init(markdown: String) {
        if let attributed = try? AttributedString(markdown: markdown,
                                                  options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            self.init(attributed)
        } else {
            self.init(markdown)
        }
    }
}
