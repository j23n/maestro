import Foundation
import PackKit

/// Comprehension signal from a text's question answers (HANDOFF.md 3.7). The first pick is the
/// one that's kept, so `correctFirstTry` counts questions whose stored choice is right.
public struct ComprehensionScore: Sendable, Hashable {
    public let textID: String
    /// Questions answered correctly on the first try.
    public let correctFirstTry: Int
    /// Total questions with a stored answer.
    public let totalAnswered: Int
    /// When the last question was answered.
    public let lastAnsweredAt: Date?

    public init(textID: String, correctFirstTry: Int, totalAnswered: Int, lastAnsweredAt: Date?) {
        self.textID = textID
        self.correctFirstTry = correctFirstTry
        self.totalAnswered = totalAnswered
        self.lastAnsweredAt = lastAnsweredAt
    }

    /// Comprehension ratio, 0.0 to 1.0.
    public var ratio: Double {
        guard totalAnswered > 0 else { return 0 }
        return Double(correctFirstTry) / Double(totalAnswered)
    }

    /// Whether comprehension is strong enough to move on to harder texts.
    public var isStrong: Bool { ratio >= 0.7 }
}

/// Computes comprehension from a text's stored answers. Pure; the app passes the decoded answers.
public enum ComprehensionModel {
    /// - Parameters:
    ///   - textID: the text these answers belong to
    ///   - answers: question ID -> the learner's stored answer
    ///   - questions: the text's questions, for correct-answer lookup
    ///   - decode: turns the stored answers JSON into question ID -> (choice, date)
    public static func score(textID: String, answersJSON: String, questions: [Question],
                             decode: (String) -> [String: (choice: Int, at: Date)]) -> ComprehensionScore? {
        let answers = decode(answersJSON)
        guard !answers.isEmpty else { return nil }

        var correct = 0
        var total = 0
        var lastAt: Date?

        for question in questions {
            guard let answer = answers[question.id] else { continue }
            total += 1
            if question.isCorrect(answer.choice) { correct += 1 }
            if lastAt.map({ answer.at > $0 }) ?? true { lastAt = answer.at }
        }

        guard total > 0 else { return nil }
        return ComprehensionScore(textID: textID, correctFirstTry: correct,
                                  totalAnswered: total, lastAnsweredAt: lastAt)
    }
}
