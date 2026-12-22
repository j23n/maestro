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

/// How to install a better voice.
struct VoiceGuideView: View {
    let language: Language
    @Environment(\.dismiss) private var dismiss

    /// Voices Apple offers for the language: two women's voices with an Enhanced or Premium download,
    /// and a man's.
    private var examples: (women: String, man: String) {
        switch language {
        case .it: ("Alice or Federica", "Luca")
        case .de: ("Anna or Petra", "Markus")
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    #if os(macOS)
                    Text("Open System Settings › Accessibility › Spoken Content › System Voice › Manage Voices.")
                    #else
                    Text("Open Settings › Accessibility › Read & Speak › Voices.")
                    #endif
                    Text("Choose \(language.name), then download a voice marked Enhanced or Premium, such as \(examples.women).")
                    Text("For dialogue, also download a male voice, such as \(examples.man), so that men and women sound different.")
                    Text("Come back to Maestro: it uses the best \(language.name) voice it finds.")
                } footer: {
                    Text("Apps can't download voices themselves, so this takes a trip to Settings.")
                }
            }
            .plainPage()
            .navigationTitle("Better \(language.name) voices")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
