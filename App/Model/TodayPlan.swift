import Foundation
import SwiftData
import LanguageCore
import PackKit
import PracticeKit

/// What Today shows (HANDOFF.md 3.10), worked out from the learner's records.
@MainActor struct TodayPlan {
    let lesson: NextLesson?
    /// How far the learner is in the lesson, 0 to 1, for a text left unfinished.
    let position: Double
    /// What Remember's review holds.
    let remember: ReviewCount
    /// Why the lesson is worth reading now, when that isn't only its level.
    let occasion: TodayPick?
    /// Other texts to choose from, each with its reason: `beside` of them next to the lesson, then more where
    /// there's room.
    let picks: [TodayPick]
    let hasRead: Bool

    static let beside = 3, more = 3

    var isNothingDue: Bool { remember.total == 0 }

    init(model: AppModel, store: RememberStore, now: Date = .now) {
        let progress = store.progressByText()
        let lastReads = store.lastReads(language: model.language)
        let learner = LearnerModel(model: model, store: store, now: now)
        let level = model.prefs.learnerLevel
        let grammar = GrammarGraph(model.grammarTopics.map {
            .init(id: $0.id, level: Level(rawValue: $0.level) ?? .b2, prerequisites: $0.prerequisites)
        })
        let read = Set(progress.values.filter { $0.finishedAt != nil }.map(\.textID))
        let inSeason = model.featuredIDs(on: now)
        let candidates = model.library.shelves(on: now, read: read).flatMap(\.texts).map { text in
            let own = progress[text.id]
            let hasBegun = own.map { $0.finishedAt == nil && $0.position > TextProgress.begun } ?? false
            let unmet = grammar.unmetPrerequisites(of: model.introduces(text.id), mastered: learner.masteredTopics, level: level)
            return LessonCandidate(id: text.id, level: Level(rawValue: text.level) ?? .b2, isInSeason: inSeason.contains(text.id),
                                   isOutOfSeason: text.text.window != nil && !inSeason.contains(text.id),
                                   known: learner.known(in: text.id) ?? 0, isRead: own?.finishedAt != nil,
                                   begunAt: hasBegun ? own?.updatedAt : nil, lastRead: lastReads[text.id] ?? own?.finishedAt,
                                   isAhead: !unmet.isEmpty)
        }
        lesson = LessonPicker.pick(candidates, level: level)
        position = lesson.flatMap { progress[$0.id]?.position } ?? 0
        hasRead = !read.isEmpty
        let opened = Set(progress.keys)
        occasion = lesson.flatMap { $0.kind == .start ? model.occasion(of: $0.id, on: now) : nil }
        picks = model.todayPicks(Self.beside + Self.more, opened: opened, lesson: lesson?.id, fading: learner.fading, on: now)
        remember = store.reviewCount(now: now) { model.text($0) }
    }
}

extension RememberStore {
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

    /// The active language's texts the learner opened last, for Look up: the latest of moving in the text and
    /// finishing one of its steps. `isAvailable` leaves out those that are gone.
    func recentTexts(limit: Int, isAvailable: (String) -> Bool) -> [RecentText] {
        let code = prefs.language.rawValue, read = TextStep.read.rawValue
        let logs = ((try? context.fetch(FetchDescriptor<StepLog>(predicate: #Predicate { $0.language == code }))) ?? [])
            .filter { !$0.skipped }
        let lastSteps = Dictionary(logs.map { ($0.textID, $0.at) }, uniquingKeysWith: { max($0, $1) })
        let lastReads = Dictionary(logs.filter { $0.step == read }.map { ($0.textID, $0.at) }, uniquingKeysWith: { max($0, $1) })
        let opened = progressByText().values
            .filter { ($0.finishedAt != nil || $0.position > TextProgress.begun) && isAvailable($0.textID) }
            .map { text in
                OpenedText(id: text.textID, openedAt: max(text.updatedAt, lastSteps[text.textID] ?? text.updatedAt),
                           readAt: text.finishedAt.map { max($0, lastReads[text.textID] ?? $0) })
            }
        return RecentTexts.list(opened, limit: limit)
    }
}
