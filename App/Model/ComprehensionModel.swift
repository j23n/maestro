import Foundation
import SwiftData
import PackKit
import PracticeKit
import SyncLogic

/// Rolling comprehension average across the learner's recent finished texts.
@MainActor struct RollingComprehension {
    /// Average comprehension ratio over the window.
    let average: Double
    /// Number of texts in the average.
    let count: Int

    init(model: AppModel, store: RememberStore, window: Int = 5) {
        let progress = store.progressByText()
        let finished = progress.values
            .filter { $0.finishedAt != nil && !$0.answersJSON.isEmpty }
            .sorted { ($0.finishedAt ?? .distantPast) > ($1.finishedAt ?? .distantPast) }
            .prefix(window)

        var scores: [Double] = []
        for p in finished {
            guard let text = model.text(p.textID),
                  let score = ComprehensionModel.score(
                    textID: p.textID,
                    answersJSON: p.answersJSON,
                    questions: text.questions,
                    decode: { json in
                        MergeRules.decodeAnswers(json).mapValues { ($0.choice, $0.at) }
                    }
                  ) else { continue }
            scores.append(score.ratio)
        }

        count = scores.count
        average = scores.isEmpty ? 0 : scores.reduce(0, +) / Double(scores.count)
    }

    /// Whether the learner is ready for more challenging content.
    var isReady: Bool { count >= 3 && average >= 0.75 }

    /// Whether the learner may need easier content.
    var needsSupport: Bool { count >= 3 && average < 0.5 }
}
