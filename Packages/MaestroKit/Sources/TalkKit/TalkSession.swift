import Foundation
import LanguageCore
import LexiconKit
import Observation
import PackKit

/// The model a conversation runs on: Apple's cloud model in the app, a scripted one in tests. Each request
/// stands alone, with the whole conversation in its prompt.
public protocol TalkModel: Sendable {
    func reply(instructions: String, prompt: String) async throws -> TalkReply
    func correct(instructions: String, prompt: String) async throws -> TalkTip.Correction
    func judge(instructions: String, prompt: String) async throws -> TalkTip.Judgment
}

/// Why the partner has no answer.
public enum TalkFailure: Error, Sendable, Hashable {
    case offline
    /// The learner has used up what Apple's cloud model gives them for now.
    case limitReached
    /// The model won't answer the learner's line, so asking again doesn't help.
    case refused
    case other
}

/// A conversation as it runs (HANDOFF.md 3.12): it asks the model for each line, checks the words, and adds
/// the tips. The view renders it.
@MainActor @Observable public final class TalkSession {
    public private(set) var talk: TalkConversation
    /// The learner's lines as they should be, by their place in `talk.lines`.
    public private(set) var tips: [Int: String] = [:]
    /// Why the learner's last line has no answer. `retry` or `takeBack` clears it.
    public private(set) var failure: TalkFailure?

    private let model: any TalkModel
    private let language: Language
    private let instructions: String
    private var check: ReplyCheck

    /// Nil when nobody has written topics for the text.
    public convenience init?(text: ReadingText, topic: TalkTopic, lookup: Lookup, model: any TalkModel) {
        guard let coreRank = text.talk?.coreRank else { return nil }
        self.init(text: TalkText(text), topic: topic, coreRank: coreRank, lookup: lookup, model: model)
    }

    init(text: TalkText, topic: TalkTopic, coreRank: Int, lookup: Lookup, model: any TalkModel) {
        let talk = TalkConversation(topic: topic)
        self.talk = talk
        self.model = model
        language = lookup.content.language
        instructions = talk.instructions(text: text, language: language)
        check = ReplyCheck(lookup: lookup, coreRank: coreRank, text: text, topic: topic)
    }

    /// The partner is working on an answer.
    public var isThinking: Bool { talk.isWaiting && !talk.isOver && failure == nil }

    /// Adds the learner's line and gets the answer. The next line can follow as soon as the answer is there;
    /// this returns once the line's tip is settled too.
    public func say(_ line: String) async {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !talk.isWaiting, !talk.isOver else { return }
        talk.say(line)
        await answer()
    }

    /// Asks the partner to say their question again in easier words.
    public func askForHelp() async {
        guard !talk.isWaiting, !talk.isOver else { return }
        talk.askForHelp(in: language)
        await answer()
    }

    /// Asks for an answer again after a failure.
    public func retry() async {
        guard failure != nil else { return }
        failure = nil
        await answer()
    }

    /// Takes the unanswered line out after a failure, for the learner to change; nil when it isn't theirs.
    public func takeBack() -> String? {
        guard failure != nil else { return nil }
        failure = nil
        return talk.takeBack()
    }

    /// The learner stops early.
    public func end() {
        talk.end()
        failure = nil
    }

    private func answer() async {
        guard let said = talk.lines.last, talk.isWaiting else { return }
        let asked = talk, place = talk.lines.count - 1
        async let tip = Self.tip(on: asked, model: model, language: language)
        do {
            let reply = try await reply(to: asked)
            guard !talk.isOver else { return }  // stopped while waiting
            guard let reply else {
                talk.end()
                return
            }
            // Only a line that got its answer counts as said: the learner may take the others back.
            check.learnerSaid(said.text)
            talk.receive(reply)
            // Somebody in distress doesn't need their grammar corrected.
            if !reply.concern, let tip = await tip { tips[place] = tip }
        } catch {
            guard !talk.isOver else { return }
            failure = error as? TalkFailure ?? .other
        }
    }

    /// The partner's next line, or nil when nothing can be shown.
    private func reply(to asked: TalkConversation) async throws -> TalkReply? {
        var check = check
        if let said = asked.lines.last { check.learnerSaid(said.text) }
        let first = try await model.reply(instructions: instructions, prompt: asked.prompt())
        switch asked.verdict(on: first, check.check(first.reply), isSecond: false) {
        case .show(let reply): return reply
        case .end: return nil
        case .askAgain(let words):
            let second = try await model.reply(instructions: instructions, prompt: asked.prompt(avoiding: words))
            guard case .show(let reply) = asked.verdict(on: second, check.check(second.reply), isSecond: true) else { return nil }
            return reply
        }
    }

    /// The corrected line, when the model finds a mistake and agrees with its own correction. A tip that
    /// can't be had is left out, and the app's own request for help needs none.
    private nonisolated static func tip(on asked: TalkConversation, model: any TalkModel, language: Language) async -> String? {
        guard let line = asked.lines.last, !line.isHelpRequest else { return nil }
        let said = line.text
        do {
            let correction = try await model.correct(instructions: TalkTip.correctionInstructions(in: language),
                                                     prompt: TalkTip.prompt(asked))
            guard TalkTip.changes(said, to: correction.corrected, in: language) else { return nil }
            let judgment = try await model.judge(instructions: TalkTip.judgmentInstructions(in: language),
                                                 prompt: TalkTip.prompt(asked, corrected: correction.corrected))
            return judgment.isGood ? correction.corrected : nil
        } catch {
            return nil
        }
    }
}
