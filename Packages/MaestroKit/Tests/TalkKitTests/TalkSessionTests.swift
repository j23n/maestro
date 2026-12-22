import Synchronization
import Testing
import LanguageCore
import LexiconKit
import PackKit
@testable import TalkKit

/// Answers with what the test wrote, in order.
final class ScriptedModel: TalkModel {
    private struct Script {
        var replies: [Result<TalkReply, TalkFailure>]
        var prompts: [String] = []
    }
    private let script: Mutex<Script>
    private let corrected: String
    private let isGood: Bool

    init(_ replies: [Result<TalkReply, TalkFailure>], corrected: String = "", isGood: Bool = true) {
        script = Mutex(Script(replies: replies))
        self.corrected = corrected
        self.isGood = isGood
    }

    /// What it was asked for replies.
    var prompts: [String] { script.withLock { $0.prompts } }

    func reply(instructions: String, prompt: String) async throws -> TalkReply {
        let next: Result<TalkReply, TalkFailure> = script.withLock {
            $0.prompts.append(prompt)
            return $0.replies.isEmpty ? .failure(.other) : $0.replies.removeFirst()
        }
        return try next.get()
    }

    func correct(instructions: String, prompt: String) async throws -> TalkTip.Correction {
        TalkTip.Correction(meaning: "", corrected: corrected)
    }

    func judge(instructions: String, prompt: String) async throws -> TalkTip.Judgment {
        TalkTip.Judgment(sameMeaning: true, correctAndNatural: isGood)
    }
}

@MainActor @Suite struct TalkSessionTests {
    func session(_ model: ScriptedModel) throws -> TalkSession {
        TalkSession(text: text, topic: tombola, coreRank: 1500, lookup: try ReplyCheckTests.lookup(), model: model)
    }

    @Test func aLineGetsAnAnswerAndATip() async throws {
        let session = try session(ScriptedModel([.success(answer("A", "Nonna vince!"))], corrected: "Mio fratello ha vinto."))
        await session.say("  Mio fratello ha vincuto. ")
        #expect(session.talk.lines.map(\.text) == [tombola.opening, "Mio fratello ha vincuto.", "Nonna vince!"])
        #expect(session.tips == [1: "Mio fratello ha vinto."])
        #expect(!session.isThinking && session.failure == nil)
    }

    @Test func aCorrectionTheModelDoubtsIsNoTip() async throws {
        let session = try session(ScriptedModel([.success(answer("A", "Nonna vince!"))], corrected: "Di Natale.", isGood: false))
        await session.say("Natale voi dire?")
        #expect(session.tips.isEmpty)
    }

    @Test func aReplyWithAnUnknownWordIsAskedForOnceMore() async throws {
        let model = ScriptedModel([.success(answer("A", "Frobla!")), .success(answer("C", "Frobla ancora!"))])
        let session = try session(model)
        await session.say("Sì.")
        #expect(model.prompts.count == 2 && model.prompts[1].contains("Don't use these words, which are too hard or misspelled: Frobla."))
        #expect(session.talk.lines.last?.text == "Che cosa mangiate?")
    }

    @Test func anEmptyReplyIsNeverShown() async throws {
        let session = try session(ScriptedModel([.success(answer("A", " ")), .success(answer("B", "…"))]))
        await session.say("Sì.")
        #expect(session.talk.lines.last?.text == "Ti arrabbi quando perdi?")
    }

    @Test func aFailureKeepsTheLineToTryAgainOrChange() async throws {
        let session = try session(ScriptedModel([.failure(.offline), .failure(.refused), .success(answer("A", "Nonna vince!"))],
                                                corrected: "Sì."))
        await session.say("Sì.")
        #expect(session.failure == .offline && !session.isThinking && session.talk.lines.count == 2)
        await session.retry()
        #expect(session.failure == .refused)
        #expect(session.takeBack() == "Sì.")
        #expect(session.failure == nil && session.talk.lines.count == 1)
        await session.say("No.")
        #expect(session.talk.lines.last?.text == "Nonna vince!")
        #expect(session.takeBack() == nil)
    }

    @Test func askingForHelpIsNoAnswerAndGetsNoTip() async throws {
        let session = try session(ScriptedModel([.success(answer("", help: true, "Nonna vince?")), .failure(.offline),
                                                 .success(answer("A", "Nonna vince!"))], corrected: "Sì, vince Nonna."))
        await session.askForHelp()
        #expect(session.talk.lines.count == 3 && session.tips.isEmpty && !session.talk.hasAnswers)
        await session.askForHelp()
        #expect(session.failure == .offline && session.takeBack() == nil && session.failure == nil)
        await session.say("Sì, vincere Nonna.")
        #expect(session.talk.lines.count == 5 && session.talk.hasAnswers && session.tips.count == 1)
    }

    @Test func somebodyInDistressGetsNoTip() async throws {
        let kind = TalkReply(meaning: "", concern: true, needsHelp: false, point: "", reply: "I'm sorry to hear that.")
        let session = try session(ScriptedModel([.success(kind)], corrected: "Sto molto male."))
        await session.say("sta molto male")
        #expect(session.talk.isOver && session.tips.isEmpty && session.talk.lines.map(\.isEnglish) == [false, false, true])
    }

    @Test func somebodyInDistressIsNeverLeftWithoutAnAnswer() async throws {
        let model = ScriptedModel([.success(TalkReply(meaning: "", concern: true, needsHelp: false, point: "", reply: " "))])
        let session = try session(model)
        await session.say("Sto molto male.")
        #expect(session.talk.lines.last?.text.contains("someone you trust") == true)
        #expect(session.talk.isOver && model.prompts.count == 1)
    }

    @Test func nothingFollowsAnEmptyLineOrTheEnd() async throws {
        let model = ScriptedModel([.success(answer("A"))])
        let session = try session(model)
        await session.say("  ")
        session.end()
        await session.say("Sì.")
        #expect(session.talk.lines.count == 1 && model.prompts.isEmpty)
    }
}
