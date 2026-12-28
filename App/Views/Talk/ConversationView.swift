import SwiftData
import SwiftUI
import LanguageCore
import PackKit
import TalkKit

/// One conversation: the lines, the tips under the learner's, and what to keep at the end. `TalkSession` runs
/// it; this view only renders it.
struct ConversationView: View {
    let textID: String
    let session: TalkSession
    let face: Face?
    /// Back to the topics.
    let another: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var showsText = false
    /// What the tips taught, worked out once the conversation is over.
    @State private var keep: [RememberItem] = []
    @FocusState private var isTyping: Bool

    private var topic: TalkTopic { session.talk.topic }
    private var isOver: Bool { session.talk.isOver }

    var body: some View {
        ScrollViewReader { scroll in
            PageScroll {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(session.talk.lines.enumerated()), id: \.offset) { n, line in
                        switch line.speaker {
                        case .partner: PartnerLine(line: line, topic: topic, face: face)
                        case .learner: learnerLine(line, tip: session.tips[n])
                        }
                    }
                    if session.isThinking {
                        ProgressView()
                            .controlSize(.small)
                            .frame(minHeight: 44)
                            .accessibilityLabel("\(topic.partner) is answering")
                    }
                    if isOver { ending }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onChange(of: session.talk.lines.count) { withAnimation { scroll.scrollTo("end", anchor: .bottom) } }
            .onChange(of: session.failure) { scroll.scrollTo("end", anchor: .bottom) }
        }
        .accessibilityIdentifier("talk.transcript")
        .safeAreaInset(edge: .bottom) {
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
        }
        .wordHelp()
        .toolbar {
            if !isOver {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsText = true } label: { Image(systemName: "doc.text") }
                        .help("Look at the text")
                        .accessibilityLabel("Look at the text")
                        .accessibilityIdentifier("talk.text")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Finish") {
                        if session.talk.hasAnswers { session.end() } else { another() }
                    }
                    .accessibilityIdentifier("talk.finish")
                }
            }
        }
        .sheet(isPresented: $showsText) { TextSheet(textID: textID) }
        .onChange(of: isOver) { _, over in
            guard over else { return }
            isTyping = false
            RememberStore(context: context, prefs: prefs, content: model.content).logStep(textID: textID, .talk)
            keep = itemsToKeep()
        }
        // The last line's tip can come after the end.
        .onChange(of: session.tips) { if isOver { keep = itemsToKeep() } }
    }

    // MARK: Lines

    private func learnerLine(_ line: TalkConversation.Line, tip: String?) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(target: line.text)
                .font(.reading(.body))
                .foregroundStyle(Theme.right.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.right.background, in: RoundedRectangle(cornerRadius: 20))
                .accessibilityLabel(Text("You: \(Text(target: line.text))"))
            if let tip {
                Text("Tip: \(Text(target: tip).font(.reading(.subheadline)))")
                    .font(.ui(.subheadline))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("talk.tip")
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        if isOver {
            VStack(spacing: 10) {
                Button("Done") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("talk.done")
                Button("Talk about something else", action: another)
                    .buttonStyle(SecondaryButtonStyle())
            }
        } else if let failure = session.failure {
            failed(failure)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Button("Help me answer") {
                    Task { await session.askForHelp() }
                }
                .font(.ui(.subheadline, .semibold))
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .disabled(session.isThinking)
                .accessibilityHint("\(topic.partner) asks again in easier words")
                .accessibilityIdentifier("talk.help")
                field
            }
        }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Your answer", text: $draft, prompt: .hint("Your answer"), axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...4)
                .font(.reading(.body))
                // The keyboard's own language would "correct" the learner's words.
                .autocorrectionDisabled()
                .focused($isTyping)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                // On iOS, Return starts a new line in a field that grows; here it sends.
                .onChange(of: draft) { _, typed in
                    guard typed.contains(where: \.isNewline) else { return }
                    draft = typed.filter { !$0.isNewline }
                    send(draft)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.outline, lineWidth: 1.5))
                .targetLanguage()
                .accessibilityIdentifier("talk.field")
            Button { send(draft) } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(session.isThinking || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send")
            .accessibilityIdentifier("talk.send")
        }
    }

    private func send(_ line: String) {
        guard !session.isThinking, !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        draft = ""
        Task { await session.say(line) }
    }

    private func failed(_ failure: TalkFailure) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message(failure))
                .font(.ui(.callout))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("talk.failure")
            if failure == .offline || failure == .other {
                Button("Try again") { Task { await session.retry() } }
                    .buttonStyle(PrimaryButtonStyle())
            }
            if failure != .limitReached {
                Button(session.talk.isRequestingHelp ? "Answer myself" : "Change my answer") {
                    draft = session.takeBack() ?? draft
                    isTyping = true
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func message(_ failure: TalkFailure) -> String {
        switch failure {
        case .offline: session.talk.isRequestingHelp ? "There's no connection." : "There's no connection. Your answer is still here."
        case .limitReached: "You've reached Apple's limit for today. You can talk again tomorrow. Practise has a role-play that always works."
        case .refused: "The AI can't answer that. Try saying something else. If you're having a hard time, please talk to someone you trust."
        case .other: session.talk.isRequestingHelp ? "No answer came back." : "No answer came back. Your answer is still here."
        }
    }

    // MARK: Ending

    @ViewBuilder private var ending: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("End of the conversation")
                .font(.ui(.footnote, .semibold))
                .foregroundStyle(Theme.secondary)
                .accessibilityIdentifier("talk.end")
            if !keep.isEmpty {
                SectionTitle("From your tips")
                ForEach(keep) { item in
                    let text = item.rowText(model: model)
                    RememberRow(item: item, title: text.title, detail: text.detail)
                }
            }
        }
        .padding(.top, 10)
    }

    /// The nouns, verbs, adjectives and adverbs that the tips changed: a verb as the form it should have been.
    private func itemsToKeep() -> [RememberItem] {
        var seen = Set<String>()
        return session.tips.sorted { $0.key < $1.key }.flatMap { n, tip -> [RememberItem] in
            guard session.talk.lines.indices.contains(n) else { return [] }
            let taught = TalkTip.newWords(in: tip, said: session.talk.lines[n].text, language: model.language)
            return tip.words.compactMap { range in
                let word = String(tip[range])
                guard taught.contains(word) else { return nil }
                let help = HelpContent(word: word, pos: WordTagger.pos(of: range, in: tip, language: model.language),
                                       in: nil, model: model)
                guard let lemmaID = help.lemmaID, ["n", "v", "adj", "adv"].contains(LemmaID.pos(of: lemmaID)) else { return nil }
                return help.items.first { $0.kind == .verbForm } ?? help.items.first { $0.kind == .word }
            }
        }
        .filter { seen.insert($0.key).inserted }
    }
}

/// What the partner says: every word opens the dictionary's help, and the line can be heard.
private struct PartnerLine: View {
    let line: TalkConversation.Line
    let topic: TalkTopic
    let face: Face?

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.openHelp) private var openHelp
    @Environment(\.helpSelection) private var helpSelection
    /// Tells this line from another with the same words.
    @State private var id = UUID()

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if let face { ArtTile(face, size: 32) }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 0) {
                    Text(target: topic.partner).font(.ui(.caption, .semibold)).foregroundStyle(Theme.secondary)
                    if !line.isEnglish {
                        Button {
                            model.speech.say(line.text, as: VoiceCasting.Speaker(name: topic.partner, gender: topic.gender))
                        } label: {
                            Image(systemName: "speaker.wave.2")
                                .font(.subheadline)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play what \(topic.partner) says")
                    }
                }
                if line.isEnglish {
                    Text(line.text).font(.ui(.body)).fixedSize(horizontal: false, vertical: true)
                } else {
                    linkedText
                        .font(Theme.readingFont(size: 19 * prefs.textScale))
                        .tint(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .environment(\.openURL, OpenURLAction { url in
                            if let n = WordLink.index(url) { open(n) }
                            return .handled
                        })
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, line.isEnglish ? 10 : 0)
            .padding(.bottom, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
            Spacer(minLength: 40)
        }
    }

    private var linkedText: Text {
        var a = AttributedString(target: line.text)
        var tapped: Range<AttributedString.Index>?
        for (n, word) in line.text.words.enumerated() {
            guard let range = Range(NSRange(word, in: line.text), in: a) else { continue }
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

    private func open(_ n: Int) {
        let words = line.text.words
        guard words.indices.contains(n) else { return }
        let pos = WordTagger.pos(of: words[n], in: line.text, language: model.language)
        openHelp(HelpContent(word: String(line.text[words[n]]), pos: pos, in: nil, model: model), selection: selection(n))
    }
}
