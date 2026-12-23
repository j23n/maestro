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
                StepSwitch(text: text, current: .listen)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: 720)
                if !SpeechPlayer.hasEnhancedVoice(for: Language.of(id: textID) ?? .it) {
                    VoiceBanner(language: Language.of(id: textID) ?? .it)
                        .padding(14)
                        .background(Theme.hint.background, in: RoundedRectangle(cornerRadius: 22))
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
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            speaker
            if shownSentence == speech.index, let segment = speech.currentSegment {
                Text(sentence(segment, current: true))
                    .font(.reading(.title2))
                    .multilineTextAlignment(.center)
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
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    /// Who is speaking, large, with the others in the text below.
    private var speaker: some View {
        let cast = FaceCasting.cast(model.text(textID)?.speakers ?? [])
        let name = speech.currentSegment?.speaker
        let others = (model.text(textID)?.speakers ?? []).filter { $0.name != name }.compactMap { cast[$0.name] }
        return VStack(spacing: 14) {
            if let face = name.flatMap({ cast[$0] }) {
                ArtTile(face, size: 164)
            } else {
                ArtTile(.of(model.library.entry(for: textID)?.pack.id), size: 164)
            }
            VStack(spacing: 4) {
                (name.map { Text(target: $0) } ?? Text("Narrator")).font(.display(.title))
                Text("\(speech.isPlaying ? "is speaking. " : "")\(position)")
                    .font(.ui(.subheadline))
                    .foregroundStyle(Theme.secondary)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 10) {
                ForEach(Array(others.prefix(5).enumerated()), id: \.offset) { ArtTile($0.element, size: 44) }
            }
        }
    }

    private var position: String { "Sentence \(speech.index + 1) of \(max(1, speech.segments.count))" }

    // MARK: Text shown

    private func transcript(_ text: ReadingText) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(speech.segments.enumerated()), id: \.element.id) { i, segment in
                        Text(sentence(segment, current: i == speech.index))
                            .font(.reading(.title3))
                            .lineSpacing(6)
                            .foregroundStyle(i == speech.index ? Theme.ink : Theme.secondary)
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
            a.highlight(r)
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
                Text(position).font(.ui(.caption)).monospacedDigit().foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 36) {
                Button { speech.previous() } label: {
                    Image(systemName: "backward.end.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous sentence")
                Button { speech.toggle() } label: {
                    Image(systemName: speech.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                }
                .buttonStyle(RoundButtonStyle(isFilled: true, size: 60))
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
                    Label(String(format: "%.1f×", prefs.speechRate), systemImage: "speedometer").frame(minHeight: 44)
                }
                #if os(macOS)
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
                #endif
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
                    Label("Repeat each sentence", systemImage: "repeat.1").labelStyle(.iconOnly)
                }
                .toggleStyle(RoundToggleStyle())
            }
            .font(.ui(.subheadline))
        }
        .padding()
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }
}

/// A toggle as a round button, filled while it's on.
private struct RoundToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(RoundButtonStyle(isFilled: configuration.isOn))
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}
