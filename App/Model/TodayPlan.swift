import Foundation
import SwiftData
import LanguageCore
import LexiconKit
import PackKit
import PracticeKit
import SyncLogic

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
    /// How ready the learner is to move up a level; nil when there isn't enough history.
    let levelReadiness: LevelReadiness?

    static let beside = 3, more = 3

    var isNothingDue: Bool { remember.total == 0 }

    init(model: AppModel, store: RememberStore, now: Date = .now) {
        let progress = store.progressByText()
        let lastReads = store.lastReads(language: model.language)
        let read = Set(progress.values.filter { $0.finishedAt != nil }.map(\.textID))
        let inSeason = model.featuredIDs(on: now)
        let opened = Set(progress.keys)

        // Learner model: word strength, grammar mastery, comprehension.
        let cards = store.allCards()
        let schedules = store.allSchedules()
        let lookups = store.allLookups()
        let drillLogs = store.allDrillLogs()
        let strengthModel = LemmaStrengthModel(
            model: model, cards: cards, schedules: schedules,
            progress: Array(progress.values), lookups: lookups,
            drillLogs: drillLogs, now: now)
        let grammarModel = GrammarMasteryModel(model: model, store: store, now: now)
        let graph = GrammarGraph.italian

        // Frequency-weighted Known % from the strength model.
        let plan = LevelPlan.plan(for: model.prefs.learnerLevel)
        let strengths = strengthModel.combinedStrengths
        var knownFractions: [String: Double] = [:]
        for (textID, counts) in model.textLemmas {
            knownFractions[textID] = KnownWords.strengthFraction(
                lemmaCounts: counts, strengths: strengths)
        }

        // Comprehension per finished text.
        var comprehensionByText: [String: Double] = [:]
        for p in progress.values {
            guard p.finishedAt != nil, !p.answersJSON.isEmpty,
                  let text = model.text(p.textID),
                  let score = ComprehensionModel.score(
                    textID: p.textID, answersJSON: p.answersJSON, questions: text.questions,
                    decode: { json in
                        MergeRules.decodeAnswers(json).mapValues { ($0.choice, $0.at) }
                    }) else { continue }
            comprehensionByText[p.textID] = score.ratio
        }

        let candidates = model.library.shelves(on: now, read: read).flatMap(\.texts).map { text in
            let own = progress[text.id]
            let hasBegun = own.map { $0.finishedAt == nil && $0.position > TextProgress.begun } ?? false
            let introduces = model.introduces(text.id)
            let unmet = introduces.flatMap {
                graph.unmetPrerequisites(of: $0, mastered: grammarModel.masteredTopics)
            }
            return LessonCandidate(
                id: text.id,
                level: Level(rawValue: text.level) ?? .b2,
                isInSeason: inSeason.contains(text.id),
                isOutOfSeason: text.text.window != nil && !inSeason.contains(text.id),
                known: knownFractions[text.id] ?? 0,
                isRead: own?.finishedAt != nil,
                begunAt: hasBegun ? own?.updatedAt : nil,
                lastRead: lastReads[text.id] ?? own?.finishedAt,
                introduces: introduces,
                unmetPrerequisites: Array(Set(unmet)),
                comprehension: comprehensionByText[text.id])
        }
        lesson = LessonPicker.pick(candidates, level: model.prefs.learnerLevel)
        position = lesson.flatMap { progress[$0.id]?.position } ?? 0
        hasRead = !read.isEmpty
        occasion = lesson.flatMap { $0.kind == .start ? model.occasion(of: $0.id, on: now) : nil }

        // Picks: refresh texts for decaying words first, then the regular rotation.
        var allPicks = model.todayPicks(Self.beside + Self.more, opened: opened, lesson: lesson?.id, on: now)
        let decaying = strengthModel.decayingLemmas()
        if !decaying.isEmpty {
            let refreshPicks = model.library.refreshTodayPicks(
                decayingLemmas: decaying,
                opened: opened.union([lesson?.id].compactMap { $0 }),
                limit: 2, on: now, news: model.news)
            allPicks = refreshPicks + allPicks
        }
        picks = Array(allPicks.prefix(Self.beside + Self.more))
        remember = store.reviewCount(now: now) { model.text($0) }

        // Level readiness, when there's enough history.
        levelReadiness = Self.computeLevelReadiness(
            model: model, strengthModel: strengthModel, grammarModel: grammarModel,
            read: read, comprehensionByText: comprehensionByText, plan: plan)
    }

    private static func computeLevelReadiness(model: AppModel, strengthModel: LemmaStrengthModel,
                                              grammarModel: GrammarMasteryModel, read: Set<String>,
                                              comprehensionByText: [String: Double],
                                              plan: LevelPlan) -> LevelReadiness? {
        let level = model.prefs.learnerLevel
        let textsAtLevel = model.library.entries.filter { $0.level == level.rawValue }
        guard !textsAtLevel.isEmpty else { return nil }

        let strongTexts = textsAtLevel.filter { text in
            read.contains(text.id) && (comprehensionByText[text.id] ?? 0) >= 0.7
        }

        // Core vocabulary at this level: lemmas up to coreRank that appear in its texts.
        let allLemmas = Set(textsAtLevel.flatMap { ($0.text.lemmas ?? [:]).keys })
        var coreTotal = 0
        var coreKnown = 0
        for lemma in allLemmas {
            guard let rank = model.content?.frequencyRank(lemma), rank <= plan.coreRank else { continue }
            coreTotal += 1
            if strengthModel.strength(of: lemma) >= 0.7 { coreKnown += 1 }
        }

        // Grammar topics at this level.
        let topicsAtLevel = model.grammarTopics.filter {
            (Level(rawValue: $0.level) ?? .b2) == level
        }
        let masteredTopics = topicsAtLevel.filter {
            GrammarMastery.isMastered(grammarModel.mastery(of: $0.id))
        }

        return LevelReadinessModel.readiness(
            level: level,
            totalTextsAtLevel: textsAtLevel.count,
            strongComprehensionTexts: strongTexts.count,
            coreVocabTotal: coreTotal,
            coreVocabKnown: coreKnown,
            grammarTopicsAtLevel: topicsAtLevel.count,
            grammarTopicsMastered: masteredTopics.count)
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
