import AVFoundation
import SwiftUI
import LanguageCore

/// Says that only the standard voice is installed, and opens the guide to a better one.
struct VoiceBanner: View {
    let language: Language
    @State private var showGuide = false

    var body: some View {
        Button {
            showGuide = true
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "waveform.badge.exclamationmark")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Only the standard \(language.name) voice is installed").font(.ui(.subheadline, .semibold))
                    Text("An Enhanced or Premium voice sounds much more natural. Tap for how to get one.")
                        .font(.ui(.footnote))
                }
                .multilineTextAlignment(.leading)
            }
            .foregroundStyle(Theme.hint.foreground)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showGuide) { VoiceGuideView(language: language).appType() }
    }
}

/// How to install a better voice, step by step. It notices when one arrives and offers to play it.
struct VoiceGuideView: View {
    let language: Language
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @Environment(\.openURL) private var openURL
    #endif
    /// The narrator's voice once it's Enhanced or Premium.
    @State private var betterVoice: String?

    /// Voices Apple offers for the language: two women's voices with an Enhanced or Premium download,
    /// and a man's.
    private var examples: (women: String, man: String) {
        switch language {
        case .it: ("Alice or Federica", "Luca")
        case .de: ("Anna or Petra", "Markus")
        }
    }

    private var sample: String {
        switch language {
        case .it: "Ciao! Oggi leggiamo una storia insieme."
        case .de: "Hallo! Heute lesen wir zusammen eine Geschichte."
        }
    }

    #if os(macOS)
    /// System Settings at Accessibility › Read & Speak, the pane that Apple's Mac User Guide opens for voices.
    private static let settings = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?TextToSpeech")
    #endif

    private var title: String { "Better \(language.name) voices" }

    var body: some View {
        page.onVoicesChange(language: language) {
            betterVoice = SpeechPlayer.hasEnhancedVoice(for: language) ? SpeechPlayer.bestVoice(for: language)?.name : nil
        }
    }

    #if os(macOS)
    /// It draws its own title and Done: the bars a sheet has for them on the Mac are white.
    private var page: some View {
        VStack(spacing: 0) {
            HStack {
                SectionTitle(title)
                Spacer(minLength: 12)
                Button { dismiss() } label: {
                    Text("Done").font(.ui(.body, .semibold)).padding(.horizontal, 16).frame(minHeight: 32).control()
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            steps
        }
        .background(Theme.background)
        .onExitCommand { dismiss() }
        // A sheet on the Mac is only as large as its content asks for, and a scroll view asks for nothing.
        .frame(width: 520, height: 600)
    }
    #else
    private var page: some View {
        NavigationStack {
            steps
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
    #endif

    private var steps: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Apple's better voices are free, but only you can download them, in the system's settings. It takes a minute or two.")
                    .foregroundStyle(Theme.secondary)
                status
                VStack(alignment: .leading, spacing: 18) {
                    #if os(macOS)
                    step(1, "Open Read & Speak", "In System Settings, it's under Accessibility.") {
                        if let url = Self.settings {
                            Button("Open System Settings") { openURL(url) }
                                .buttonStyle(SecondaryButtonStyle(fullWidth: false))
                                .padding(.top, 6)
                        }
                    }
                    step(2, "Click the info button beside System voice", "It's the small i in a circle. It opens the languages and their voices.")
                    step(3, "Choose \(language.name) on the left, then click Voice", "Download one marked Enhanced or Premium, such as \(examples.women).")
                    #else
                    step(1, "Open the Settings app", "Go to Accessibility, then Read & Speak.")
                    step(2, "Tap Voices, then \(language.name)", "If there is a Voice row, tap it to see the list.")
                    step(3, "Download a better voice", "Pick one marked Enhanced or Premium, such as \(examples.women).")
                    #endif
                    step(4, "Add a man's voice for dialogues", "Such as \(examples.man), so that men and women sound different.")
                    step(5, "Come back to Maestro", "It uses the best \(language.name) voice it finds. There is nothing to switch on.")
                }
            }
            .padding(20)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
    }

    private var status: some View {
        HStack(spacing: 12) {
            Image(systemName: betterVoice == nil ? "circle" : "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(betterVoice == nil ? Theme.outline : Theme.ink)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(betterVoice.map { "\($0) is installed" } ?? "Only the standard voice is installed").font(.ui(.body, .semibold))
                if betterVoice == nil {
                    Text("This changes by itself once a better one is downloaded.").font(.ui(.footnote)).foregroundStyle(Theme.secondary)
                }
            }
            Spacer(minLength: 8)
            Button { model.speech.say(sample) } label: {
                Image(systemName: "speaker.wave.2.fill")
            }
            .buttonStyle(RoundButtonStyle())
            .accessibilityLabel("Play the voice")
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voiceGuide.status")
    }

    private func step<Extra: View>(_ number: Int, _ title: String, _ detail: String,
                                   @ViewBuilder extra: () -> Extra = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.ui(.subheadline, .bold))
                .foregroundStyle(Theme.inkOnPeach)
                .frame(width: 30, height: 30)
                .background(Theme.button, in: Circle())
                .accessibilityLabel("Step \(number)")
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(.body, .semibold))
                Text(detail).font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                extra()
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// Runs when the page appears, when its language changes, and whenever a voice is installed or removed,
    /// which happens in the system's settings while the app is behind them.
    func onVoicesChange(language: Language, _ update: @escaping () -> Void) -> some View {
        modifier(VoicesChange(language: language, update: update))
    }
}

private struct VoicesChange: ViewModifier {
    let language: Language
    let update: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear(perform: update)
            .onChange(of: language) { update() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { update() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)
                .receive(on: DispatchQueue.main)) { _ in update() }
    }
}
