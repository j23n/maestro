import Foundation
import Testing
import PackKit
@testable import PracticeKit

@Suite struct ComprehensionTests {
    func question(_ id: String, correct: Int) -> Question {
        // Decode from JSON since Question's memberwise initializer is internal to PackKit.
        // QuestionAnswer codes as a single value: .option(n) is the bare integer n.
        let json = #"{"id": "\#(id)", "type": "choice", "prompt": "", "promptEN": "", "options": ["a", "b", "c"], "answer": \#(correct), "answerSentences": []}"#
        return try! JSONDecoder().decode(Question.self, from: Data(json.utf8))
    }

    @Test func noAnswersNoScore() {
        let score = ComprehensionModel.score(
            textID: "t1", answersJSON: "",
            questions: [question("q1", correct: 1)],
            decode: { _ in [:] })
        #expect(score == nil)
    }

    @Test func allCorrect() {
        let answers = ["q1": (choice: 1, at: Date()), "q2": (choice: 0, at: Date())]
        let score = ComprehensionModel.score(
            textID: "t1", answersJSON: "{}",
            questions: [question("q1", correct: 1), question("q2", correct: 0)],
            decode: { _ in answers })
        #expect(score?.correctFirstTry == 2)
        #expect(score?.totalAnswered == 2)
        #expect(score?.ratio == 1.0)
        #expect(score?.isStrong == true)
    }

    @Test func allWrong() {
        let answers = ["q1": (choice: 0, at: Date()), "q2": (choice: 2, at: Date())]
        let score = ComprehensionModel.score(
            textID: "t1", answersJSON: "{}",
            questions: [question("q1", correct: 1), question("q2", correct: 0)],
            decode: { _ in answers })
        #expect(score?.correctFirstTry == 0)
        #expect(score?.ratio == 0.0)
        #expect(score?.isStrong == false)
    }

    @Test func partialComprehension() {
        let answers = [
            "q1": (choice: 1, at: Date()),
            "q2": (choice: 2, at: Date()),
            "q3": (choice: 0, at: Date()),
        ]
        let score = ComprehensionModel.score(
            textID: "t1", answersJSON: "{}",
            questions: [question("q1", correct: 1), question("q2", correct: 0), question("q3", correct: 0)],
            decode: { _ in answers })
        #expect(score?.correctFirstTry == 2)
        #expect(score?.totalAnswered == 3)
        #expect(abs(score!.ratio - 2.0/3.0) < 0.001)
    }

    @Test func unansweredQuestionsExcluded() {
        let answers = ["q1": (choice: 1, at: Date())]
        let score = ComprehensionModel.score(
            textID: "t1", answersJSON: "{}",
            questions: [question("q1", correct: 1), question("q2", correct: 0)],
            decode: { _ in answers })
        #expect(score?.totalAnswered == 1)
        #expect(score?.ratio == 1.0)
    }

    @Test func lastAnsweredAtIsMaximum() {
        let earlier = Date(timeIntervalSince1970: 1000)
        let later = Date(timeIntervalSince1970: 2000)
        let answers = ["q1": (choice: 1, at: earlier), "q2": (choice: 0, at: later)]
        let score = ComprehensionModel.score(
            textID: "t1", answersJSON: "{}",
            questions: [question("q1", correct: 1), question("q2", correct: 0)],
            decode: { _ in answers })
        #expect(score?.lastAnsweredAt == later)
    }

    @Test func strongThreshold() {
        #expect(ComprehensionScore(textID: "t", correctFirstTry: 7, totalAnswered: 10, lastAnsweredAt: nil).isStrong)
        #expect(!ComprehensionScore(textID: "t", correctFirstTry: 6, totalAnswered: 10, lastAnsweredAt: nil).isStrong)
        #expect(!ComprehensionScore(textID: "t", correctFirstTry: 0, totalAnswered: 0, lastAnsweredAt: nil).isStrong)
    }
}
