import SwiftUI
import LanguageCore
import PackKit
import TalkKit

/// Talk (HANDOFF.md 3.12): the learner picks a topic, then talks about the text with its partner.
struct TalkView: View {
    let textID: String

    @Environment(AppModel.self) private var model
    @State private var session: TalkSession?

    var body: some View {
        Group {
            if let text = model.text(textID), let talk = text.talk {
                if let session {
                    ConversationView(textID: textID, session: session, face: text.face(of: session.talk.topic)) { self.session = nil }
                        .id(ObjectIdentifier(session))
                } else {
                    topics(talk, of: text)
                }
            } else {
                EmptyState(title: "Nothing to talk about", message: "This text has no conversations.",
                           systemImage: "bubble.left.and.bubble.right")
            }
        }
        .background(Theme.background)
        .navigationTitle(session?.talk.topic.partner ?? "Talk")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .hidesTabBarOnPhone()
    }

    private func topics(_ talk: TextTalk, of text: ReadingText) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StepSwitch(text: text, current: .talk).padding(.bottom, 20)
                Text("What do you want to talk about?")
                    .font(.display(.title))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 12)
                ForEach(talk.topics) { topic in
                    topicRow(topic, face: text.face(of: topic)) { start(topic, text) }
                }
                Text(note)
                    .font(.ui(.footnote))
                    .foregroundStyle(Theme.secondary)
                    .padding(.top, 16)
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var note: String {
        switch model.talk.status {
        case .ready: "You talk with an AI playing somebody, for about six answers. What you write goes to Apple's cloud, which doesn't keep it."
        case .offline: "Talk needs a connection. Without one, Practise has a role-play."
        case .notReady, .absent: "Talk needs Apple Intelligence, which isn't ready on this device. Practise has a role-play."
        }
    }

    private func topicRow(_ topic: TalkTopic, face: Face?, start: @escaping () -> Void) -> some View {
        Button(action: start) {
            HStack(spacing: 14) {
                if let face { ArtTile(face, size: 44) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.title).font(.ui(.body, .semibold)).foregroundStyle(Theme.ink)
                    Text("With \(Text(target: topic.partner))").font(.ui(.subheadline)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                RowChevron()
            }
            .padding(.vertical, 13)
            .frame(minHeight: 70)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.talk.status != .ready)
        .accessibilityIdentifier("talk.topic")
    }

    private func start(_ topic: TalkTopic, _ text: ReadingText) {
        guard let lookup = model.lookup, let cloud = model.talk.model else { return }
        session = TalkSession(text: text, topic: topic, lookup: lookup, model: cloud)
    }
}

private extension ReadingText {
    /// The partner's face: the one they have in the text, or for a friend who isn't in it, one nobody there has.
    func face(of topic: TalkTopic) -> Face? {
        FaceCasting.cast(speakers + [Speaker(name: topic.partner, gender: topic.gender.rawValue)])[topic.partner]
    }
}
