import SwiftData
import SwiftUI
import LanguageCore
import PackKit

/// The Listen tab (HANDOFF.md 3.6): voice-quality banner, Continue, Listen first, Listen again.
struct ListenView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \TextProgress.updatedAt, order: .reverse) private var progress: [TextProgress]

    var body: some View {
        let read = Set(progress.filter { $0.maxFractionRead > 0.5 || $0.finishedAt != nil }.map(\.textID))
        let entries = model.entries
        List {
            if !SpeechPlayer.hasEnhancedVoice(for: model.language) {
                Section { VoiceBanner(language: model.language) }
                    .listRowBackground(Theme.warning.background)
            }
            if let current = model.speech.currentSegment, let textID = current.id.split(separator: "#").first.map(String.init),
               let entry = entries.first(where: { $0.id == textID }) {
                LabeledSection("Continue") {
                    NavigationLink(value: Route.listen(entry.id)) {
                        ListenRow(entry: entry, systemImage: model.speech.isPlaying ? "speaker.wave.2.fill" : "play.fill")
                    }
                }
            }
            let fresh = entries.filter { !read.contains($0.id) }
            if !fresh.isEmpty {
                Section {
                    ForEach(fresh) { entry in
                        NavigationLink(value: Route.listen(entry.id)) {
                            ListenRow(entry: entry, systemImage: "ear")
                        }
                    }
                } header: {
                    SectionLabel("Listen first")
                } footer: {
                    Text("Hear a new text before you read it, with the text hidden.")
                }
            }
            let again = entries.filter { read.contains($0.id) }
            if !again.isEmpty {
                LabeledSection("Listen again") {
                    ForEach(again) { entry in
                        NavigationLink(value: Route.listen(entry.id)) {
                            ListenRow(entry: entry, systemImage: "arrow.counterclockwise")
                        }
                    }
                }
            }
        }
        .plainPage()
        .navigationTitle("Listen")
    }
}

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
                    Text("Only the standard \(language.name) voice is installed").font(.subheadline.weight(.semibold))
                    Text("An Enhanced or Premium voice sounds much more natural. Tap for how to get one.")
                        .font(.footnote)
                }
                .multilineTextAlignment(.leading)
            }
            .foregroundStyle(Theme.warning.foreground)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showGuide) { VoiceGuideView(language: language) }
    }
}

struct ListenRow: View {
    let entry: LibraryEntry
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: 32, height: 32)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(target: entry.title).font(.system(.body, design: .serif).weight(.semibold))
                HStack(spacing: 6) {
                    LevelTag(level: entry.level)
                    Text("about \(max(1, entry.words / 130)) min").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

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
