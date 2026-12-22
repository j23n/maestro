import Foundation
import SwiftData
import LanguageCore
import PackKit
import PracticeKit
import SyncLogic

/// What Today shows (HANDOFF.md 3.10), worked out from the learner's records.
@MainActor struct TodayPlan {
    let lesson: NextLesson?
    /// How far the learner is in the lesson, 0 to 1, for a text left unfinished.
    let position: Double
    let dueCards: Int
    let comprehension: ComprehensionReview.Due?
    let grammar: GrammarReview.Due?
    let newTexts: TodayCard?
    let hasRead: Bool

    var isNothingDue: Bool { dueCards == 0 && comprehension == nil && grammar == nil }

    init(model: AppModel, store: RememberStore, now: Date = .now) {
        let progress = store.progressByText()
        let lastReads = store.lastReads(language: model.language)
        let known = KnownWordsModel(model: model, cards: store.allCards(), progress: Array(progress.values))
        let read = Set(progress.values.filter { $0.finishedAt != nil }.map(\.textID))
        let inSeason = model.featuredIDs(on: now)
        let candidates = model.library.shelves(on: now, read: read).flatMap(\.texts).map { text in
            let own = progress[text.id]
            let hasBegun = own.map { $0.finishedAt == nil && $0.position > TextProgress.begun } ?? false
            return LessonCandidate(id: text.id, level: Level(rawValue: text.level) ?? .b2, isInSeason: inSeason.contains(text.id),
                                   known: known.fractions[text.id] ?? 0, isRead: own?.finishedAt != nil,
                                   begunAt: hasBegun ? own?.updatedAt : nil, lastRead: lastReads[text.id] ?? own?.finishedAt)
        }
        lesson = LessonPicker.pick(candidates, level: Level(rawValue: model.prefs.level) ?? .a1)
        position = lesson.flatMap { progress[$0.id]?.position } ?? 0
        hasRead = !read.isEmpty
        newTexts = model.todayCard(opened: Set(progress.keys), lesson: lesson?.id, on: now)
        dueCards = store.queue(now: now).count
        comprehension = store.comprehensionDue(now: now) { model.text($0) }
        grammar = store.grammarDue(language: model.language, now: now) { model.text($0) }
    }
}

extension RememberStore {
    func allCards() -> [Card] { (try? context.fetch(FetchDescriptor<Card>())) ?? [] }

    /// The latest record of each of the active language's texts.
    func progressByText() -> [String: TextProgress] {
        let code = prefs.language.rawValue
        let records = (try? context.fetch(FetchDescriptor<TextProgress>(predicate: #Predicate { $0.language == code }))) ?? []
        return Dictionary(records.map { ($0.textID, $0) }, uniquingKeysWith: { $0.updatedAt >= $1.updatedAt ? $0 : $1 })
    }

    /// When each of a language's texts was last read to its end on this device.
    func lastReads(language: Language) -> [String: Date] {
        let code = language.rawValue, read = TextStep.read.rawValue
        let logs = (try? context.fetch(FetchDescriptor<StepLog>(predicate: #Predicate { $0.language == code && $0.step == read }))) ?? []
        return Dictionary(logs.map { ($0.textID, $0.at) }, uniquingKeysWith: { max($0, $1) })
    }

    /// The text whose questions are due the longest, with the ones to ask.
    func comprehensionDue(now: Date = .now, text: (String) -> ReadingText?) -> ComprehensionReview.Due? {
        let read = progressByText().values.compactMap { progress -> ReadText? in
            guard let finishedAt = progress.finishedAt, let questions = text(progress.textID)?.questions else { return nil }
            return ReadText(id: progress.textID, finishedAt: finishedAt, questions: questions.map(\.id),
                            answered: MergeRules.decodeAnswers(progress.answersJSON).mapValues(\.at))
        }
        return ComprehensionReview.due(read.sorted { ($0.finishedAt, $0.id) < ($1.finishedAt, $1.id) }, now: now)
    }

    /// The drills on the grammar topic missed last.
    func grammarDue(language: Language, now: Date = .now, text: (String) -> ReadingText?) -> GrammarReview.Due? {
        GrammarReview.due(drillRecords(language: language), now: now) { record in
            text(record.textID)?.practice.first { $0.stableKey == record.drillKey }
        }
    }
}
