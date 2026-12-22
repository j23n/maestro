import SwiftUI
import LanguageCore
import PackKit

/// Listen (HANDOFF.md 3.6): who is speaking, with the text hidden until the learner asks for the sentence or
/// for all of it; then the current sentence and word highlighted. Scrubber by sentence, previous /
/// play-pause / next, speed, repeat.
struct PlayerView: View {
    let textID: String

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @State private var showsText = false
    /// The sentence the learner asked to see while the text is hidden.
    @State private var shownSentence: Int?

    private var speech: SpeechPlayer { model.speech }

    var body: some View {
        if let text = model.text(textID) {
            VStack(spacing: 0) {
                if !SpeechPlayer.hasEnhancedVoice(for: Language.of(id: textID) ?? .it) {
                    VoiceBanner(language: Language.of(id: textID) ?? .it)
                        .padding(14)
                        .background(Theme.warning.background, in: RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .frame(maxWidth: 720)
                }
                if showsText { transcript(text) } else { hidden }
                controls
            }
            .background(Theme.background)
            .navigationTitle(text.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .hidesTabBarOnPhone()
            .onAppear { prepare(text) }
        } else {
            EmptyState(title: "Text not available", message: "This text isn't in the packs on this device.",
                       systemImage: "doc.questionmark")
        }
    }

    private func prepare(_ text: ReadingText) {
        let segments = ReaderView.segments(text)
        if speech.segments.first?.id != segments.first?.id {
            speech.rate = prefs.speechRate
            speech.load(segments)
        }
    }

    // MARK: Text hidden

    private var hidden: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 8) {
                if let speaker = speech.currentSegment?.speaker {
                    Text(target: speaker).font(.system(.largeTitle, design: .serif).weight(.semibold))
                        .foregroundStyle(model.colors(of: textID).text)
                } else {
                    Text("Narrator").font(.system(.largeTitle, design: .serif).weight(.semibold))
                        .foregroundStyle(model.colors(of: textID).text)
                }
                Text("\(speech.isPlaying ? "is speaking. " : "")\(position)").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            if shownSentence == speech.index, let segment = speech.currentSegment {
                Text(sentence(segment, current: true))
                    .font(.system(.title2, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("listen.sentence")
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button("Repeat") { speech.replay() }
                Button("Show this one") { shownSentence = speech.index }
                    .disabled(shownSentence == speech.index)
                    .accessibilityIdentifier("listen.showSentence")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(20)
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private var position: String { "Sentence \(speech.index + 1) of \(max(1, speech.segments.count))" }

    // MARK: Text shown

    private func transcript(_ text: ReadingText) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(speech.segments.enumerated()), id: \.element.id) { i, segment in
                        Text(sentence(segment, current: i == speech.index))
                            .font(.system(size: 20, design: .serif))
                            .lineSpacing(6)
                            .foregroundStyle(i == speech.index ? Theme.ink : Color.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { speech.jump(to: i) }
                            .id(i)
                    }
                }
                .padding(20)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: speech.index) { _, i in
                withAnimation { proxy.scrollTo(i, anchor: .center) }
            }
        }
    }

    private func sentence(_ segment: SpeechSegment, current: Bool) -> AttributedString {
        var a = AttributedString(segment.text)
        a.languageIdentifier = TargetLanguage.current.bcp47
        if current, let word = speech.wordRange, let r = Range(word, in: a) {
            a[r].backgroundColor = model.colors(of: textID).tint
        }
        return a
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if speech.segments.count > 1 {
                Slider(value: Binding(get: { Double(speech.index) },
                                      set: { speech.jump(to: Int($0.rounded())) }),
                       in: 0...Double(speech.segments.count - 1), step: 1)
                    .accessibilityLabel("Sentence")
                    .accessibilityValue("\(speech.index + 1) of \(speech.segments.count)")
            }
            if showsText {
                Text(position).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(spacing: 36) {
                Button { speech.previous() } label: {
                    Image(systemName: "backward.end.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous sentence")
                Button { speech.toggle() } label: {
                    Image(systemName: speech.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                }
                .accessibilityLabel(speech.isPlaying ? "Pause" : "Play")
                Button { speech.next() } label: {
                    Image(systemName: "forward.end.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next sentence")
            }
            .buttonStyle(.plain)
            HStack {
                Menu {
                    Picker("Speed", selection: Binding(get: { prefs.speechRate }, set: { rate in
                        prefs.speechRate = rate
                        speech.rate = rate
                    })) {
                        Text("0.6×").tag(0.6)
                        Text("0.7×").tag(0.7)
                        Text("0.8×").tag(0.8)
                        Text("0.9×").tag(0.9)
                        Text("1×").tag(1.0)
                    }
                } label: {
                    Label(String(format: "%.1f×", prefs.speechRate), systemImage: "speedometer")
                }
                Spacer()
                Button {
                    showsText.toggle()
                } label: {
                    Label(showsText ? "Hide the text" : "Show the text", systemImage: showsText ? "eye.slash" : "eye")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("listen.showText")
                Spacer()
                Toggle(isOn: Binding(get: { speech.repeatEach }, set: { speech.repeatEach = $0 })) {
                    Label("Repeat each sentence", systemImage: "repeat.1").labelStyle(.iconOnly).frame(minHeight: 44)
                }
                .toggleStyle(.button)
            }
            .font(.subheadline)
        }
        .padding()
        .background(Theme.background)
    }
}
