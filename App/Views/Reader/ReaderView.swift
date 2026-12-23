import SwiftData
import SwiftUI
import LanguageCore
import PackKit

/// The reader (HANDOFF.md 3.1): clean serif text with a small face beside each speaker, nothing highlighted but
/// the current selection.
/// Tapping a word opens help. Reaching the end marks the text read, and its last button opens Practise.
struct ReaderView: View {
    let textID: String

    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: TokenSelection?
    @State private var help: HelpContent?
    @State private var showHelp = false
    /// Nil until the first change in how the text scrolls, which a text that is never scrolled may not have.
    @State private var scrolled: ScrollReading?
    /// The heights of the whole page, of the screen it scrolls in and of what follows the text; 0 until they
    /// are laid out.
    @State private var pageHeight: CGFloat = 0
    @State private var screenHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    @State private var scrollPosition = ScrollPosition()
    /// Where a text begun earlier goes on, 0 to 1, until the reader has scrolled there.
    @State private var resumeAt: Double?
    @State private var scrolledToEnd = false
    /// Whether this visit's reading was already logged: leaving through Practise and coming back isn't a second one.
    @State private var isLogged = false

    var body: some View {
        if let text = model.text(textID) {
            reader(text)
        } else {
            EmptyState(title: "Text not available", message: "This text isn't in the packs on this device.",
                       systemImage: "doc.questionmark")
        }
    }

    private func reader(_ text: ReadingText) -> some View {
        let starts = Self.blockStarts(text)
        let highlighted = Set(help?.tokenIndices ?? [])
        let spoken = spokenSentence(text)
        let faces = FaceCasting.cast(text.speakers)
        let size = Theme.readingSize(regular: sizeClass == .regular, scale: prefs.textScale)
        let spacing = size * 0.9, margin: CGFloat = 16
        return ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                header(text)
                ForEach(Array(text.blocks.enumerated()), id: \.offset) { i, block in
                    BlockView(block: block, startIndex: starts[i], selection: selection, highlighted: highlighted,
                              spokenSentence: spoken, size: size, faces: faces, isWide: sizeClass != .compact)
                }
                footer(text)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 + spacing + margin }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, margin)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = $0 }
        }
        .accessibilityIdentifier("reader")
        .background(Theme.background)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { screenHeight = $0 }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: ScrollReading.self) { geo in
            ScrollReading(offset: max(0, geo.contentOffset.y + geo.contentInsets.top),
                          height: max(0, geo.contentSize.height - geo.containerSize.height))
        } action: { _, new in
            if let start = resumeAt, !new.fitsScreen {
                resumeAt = nil
                scrollPosition.scrollTo(y: start * new.height)
                return
            }
            scrolled = new
            // While the text is laid out its end can seem to be on the screen, so before any scrolling that only
            // counts on leaving.
            if new.offset > 0 && isAtEnd(new) { scrolledToEnd = true }
        }
        .environment(\.openURL, OpenURLAction { url in
            open(url, in: text)
            return .handled
        })
        .modifier(HelpPresentation(isPresented: $showHelp, help: help))
        .onChange(of: showHelp) { _, shown in
            if !shown {
                selection = nil
                help = nil
            }
        }
        .navigationTitle(text.title)
        #if DEBUG
        .task {
            guard let t = UITestLaunch.token(in: text),
                  let url = URL(string: "maestro-token://t/\(t.sentence)/\(t.token)") else { return }
            // Present help once the push has finished.
            try? await Task.sleep(for: .milliseconds(600))
            open(url, in: text)
        }
        #endif
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar { toolbar(text) }
        .hidesTabBarOnPhone()
        .onAppear {
            guard scrolled == nil, let progress = RememberStore(context: context, prefs: prefs).progress(for: textID),
                  progress.finishedAt == nil, progress.position > TextProgress.begun else { return }
            resumeAt = progress.position
        }
        .onDisappear { saveProgress() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { saveProgress() }
        }
    }

    // MARK: Pieces

    private func header(_ text: ReadingText) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(target: text.title)
                .font(.display(.largeTitle))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                LevelTag(level: text.level)
                Text("\(collectionTitle(text)) · \(text.wordCount) words")
                    .font(.ui(.footnote))
                    .foregroundStyle(Theme.secondary)
            }
            StepSwitch(text: text, current: .read).padding(.top, 8)
        }
        .padding(.bottom, 4)
    }

    private func footer(_ text: ReadingText) -> some View {
        VStack(spacing: 12) {
            Divider().padding(.vertical, 8)
            NavigationLink(value: Route.practice(text.id)) {
                Text("Practise this text")
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("reader.practice")
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ text: ReadingText) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                readAloud(text)
            } label: {
                Image(systemName: isPlayingThis(text) ? "pause.circle" : "play.circle")
            }
            .accessibilityLabel(isPlayingThis(text) ? "Pause reading aloud" : "Read aloud")

            Menu {
                Picker("Text size", selection: Bindable(prefs).textScale) {
                    Text("Small").tag(0.85)
                    Text("Default").tag(1.0)
                    Text("Large").tag(1.15)
                    Text("Larger").tag(1.3)
                    Text("Largest").tag(1.5)
                }
            } label: {
                Image(systemName: "textformat.size")
            }
            .accessibilityLabel("Text size")
        }
    }

    // MARK: Actions

    private func open(_ url: URL, in text: ReadingText) {
        let parts = url.pathComponents.filter { $0 != "/" }.compactMap(Int.init)
        guard url.scheme == "maestro-token", parts.count == 2 else { return }
        let sentences = text.sentences
        guard sentences.indices.contains(parts[0]), sentences[parts[0]].tokens.indices.contains(parts[1]) else { return }
        let sel = TokenSelection(sentenceIndex: parts[0], tokenIndex: parts[1])
        selection = sel
        help = HelpContent(text: text, sentence: sentences[parts[0]], tokenIndex: parts[1], content: model.content)
        showHelp = true
    }

    /// Whether the last line of the text has come onto the screen: only the button after it may still be below.
    private func isAtEnd(_ reading: ScrollReading) -> Bool {
        footerHeight > 0 && reading.height - reading.offset <= footerHeight
    }

    private func saveProgress() {
        let store = RememberStore(context: context, prefs: prefs, content: model.content)
        guard pageHeight > 0, screenHeight > 0, footerHeight > 0 else { return }
        let scrolled = scrolled ?? ScrollReading(offset: 0, height: max(0, pageHeight - screenHeight))
        if scrolledToEnd || isAtEnd(scrolled) {
            guard !isLogged else { return }
            isLogged = true
            store.finishReading(textID: textID)
        } else if scrolled.fraction > TextProgress.begun, store.progress(for: textID)?.finishedAt == nil {
            store.updateProgress(textID: textID, position: scrolled.fraction)
        }
    }

    private func readAloud(_ text: ReadingText) {
        let speech = model.speech
        if isPlayingThis(text) {
            speech.pause()
            return
        }
        if speech.segments.first?.id.hasPrefix("\(text.id)#") == true {
            speech.play()
            return
        }
        speech.rate = prefs.speechRate
        speech.load(Self.segments(text))
        speech.play()
    }

    private func isPlayingThis(_ text: ReadingText) -> Bool {
        model.speech.isPlaying && model.speech.currentSegment?.id.hasPrefix("\(text.id)#") == true
    }

    private func spokenSentence(_ text: ReadingText) -> Int? {
        guard model.speech.isPlaying, let id = model.speech.currentSegment?.id,
              id.hasPrefix("\(text.id)#") else { return nil }
        return Int(id.dropFirst(text.id.count + 1))
    }

    private func collectionTitle(_ text: ReadingText) -> String {
        model.library.entry(for: text.id)?.pack.title ?? text.collection
    }

    /// Speech segments for a text: one per sentence, IDs "<textID>#<global sentence index>".
    static func segments(_ text: ReadingText) -> [SpeechSegment] {
        var out: [SpeechSegment] = []
        for block in text.blocks {
            for sentence in block.sentences {
                let dialogue = block.type == .dialogue
                out.append(SpeechSegment(id: "\(text.id)#\(out.count)", text: sentence.text,
                                         speaker: dialogue ? block.speaker : nil,
                                         gender: dialogue ? block.speakerGender : nil))
            }
        }
        return out
    }

    /// The global index of each block's first sentence.
    static func blockStarts(_ text: ReadingText) -> [Int] {
        var starts: [Int] = []
        var n = 0
        for block in text.blocks {
            starts.append(n)
            n += block.sentences.count
        }
        return starts
    }
}

/// How far down the text the reader is.
private struct ScrollReading: Equatable {
    /// How far the text is scrolled, in points.
    let offset: Double
    /// How far it can scroll; 0 when it fits the screen.
    let height: Double
    var fitsScreen: Bool { height <= 0 }
    /// 0 at the top, 1 at the end.
    var fraction: Double { fitsScreen ? 1 : min(1, offset / height) }
}

/// Where tapped-word help appears, in the reader and on the reference pages: a sheet on the iPhone (and the iPad in compact width), an
/// inspector beside the text on the iPad and the Mac, so the learner can keep tapping words.
///
/// The reader is a NavigationStack destination. An inspector there that held a NavigationStack of its
/// own froze iOS as soon as the reader was pushed, and the stack then fell back to its root. So the
/// inspector has no stack: help's links push onto the reader's stack. The sheet is a separate
/// presentation, so it has a stack of its own.
struct HelpPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let help: HelpContent?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content.inspector(isPresented: $isPresented) { panel }
        #else
        // Both stay attached, so a size class change doesn't rebuild the reader; each shows only in
        // its own size class. Each closes help only from its own size class, so the one hiding on a
        // size class change doesn't close help that is moving to the other.
        let regular = sizeClass == .regular
        let shown = $isPresented
        let inspector = Binding(get: { shown.wrappedValue && regular },
                                set: { if $0 || regular { shown.wrappedValue = $0 } })
        let sheet = Binding(get: { shown.wrappedValue && !regular },
                            set: { if $0 || !regular { shown.wrappedValue = $0 } })
        content
            .inspector(isPresented: inspector) { panel }
            .sheet(isPresented: sheet) {
                NavigationStack {
                    if let help {
                        HelpView(help: help, inSheet: true) { isPresented = false }.background(Theme.background).withRoutes()
                    }
                }
                .appType()
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.background)
            }
        #endif
    }

    private var panel: some View {
        Group {
            if let help {
                HelpView(help: help) { isPresented = false }.background(Theme.background)
            }
        }
        .inspectorColumnWidth(min: 300, ideal: 360, max: 440)
    }
}

/// One block of text, every word a link that opens help.
struct BlockView: View {
    let block: Block
    let startIndex: Int
    let selection: TokenSelection?
    let highlighted: Set<Int>
    let spokenSentence: Int?
    let size: CGFloat
    /// The speakers' faces by name; empty for a text nobody speaks in.
    var faces: [String: Face] = [:]
    /// With room for the faces in a column of their own, on the iPad and the Mac.
    var isWide = false

    var body: some View {
        if isWide && !faces.isEmpty {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let face { ArtTile(face, size: 40) } else { Color.clear.frame(height: 1) }
                }
                .frame(width: 40)
                lines
            }
        } else {
            lines
        }
    }

    private var face: Face? { block.type == .dialogue ? block.speaker.flatMap { faces[$0] } : nil }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 2) {
            if block.type == .dialogue, let speaker = block.speaker {
                HStack(spacing: 8) {
                    if !isWide, let face { ArtTile(face, size: 24) }
                    Text(target: speaker).font(.ui(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                }
            }
            Text(attributed)
                .font(Theme.readingFont(size: size))
                .lineSpacing(size * 0.45)
                .tint(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, block.type == .verse || block.type == .sign ? 16 : 0)
        }
    }

    private var attributed: AttributedString {
        var a = AttributedString(block.text)
        a.languageIdentifier = TargetLanguage.current.bcp47
        for (j, sentence) in block.sentences.enumerated() {
            let si = startIndex + j
            if spokenSentence == si,
               let r = Range(NSRange(location: sentence.r.start, length: sentence.r.length), in: a) {
                a[r].backgroundColor = Theme.spoken
            }
            for (k, token) in sentence.tokens.enumerated() where token.isWord {
                let ns = NSRange(location: sentence.r.start + token.r.start, length: token.r.length)
                guard let r = Range(ns, in: a) else { continue }
                if selection?.sentenceIndex == si && highlighted.contains(k) {
                    // Its help is open, so it isn't a link: a link would keep the page's ink on the peach.
                    a.highlight(r)
                } else {
                    a[r].link = URL(string: "maestro-token://t/\(si)/\(k)")
                }
            }
        }
        return a
    }
}
