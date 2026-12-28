import Foundation
import Testing
import LanguageCore
import PackKit
@testable import PracticeKit

private func drill(_ id: String, _ strand: Strand, topic: String = "x", core: Bool = false, kind: String = "gap",
                   recipe: String = "r", recycled: Bool = false) -> Drill {
    Drill(id: id, kind: kind, recipe: recipe, topic: topic, sentence: "s1", prompt: "", recycled: recycled,
          strand: strand.rawValue, core: core, key: "k\(id)")
}

@Suite struct FunctionHeadingTests {
    let functions: [TextFunction]

    init() throws {
        let json = #"[{"id": "ordering", "name": "Ordering food and drink", "label": "Ordering"}]"#
        functions = try JSONDecoder().decode([TextFunction].self, from: Data(json.utf8))
    }

    private func say(_ kind: String, answers: [String], function: String = "ordering", label: String? = nil) -> Drill {
        Drill(id: "d1", kind: kind, recipe: "r", topic: "functions", sentence: "s1", prompt: "", answers: answers,
              strand: Strand.say.rawValue, function: function, label: label)
    }

    @Test func aSayDrillNamesItsFunction() {
        #expect(say("say", answers: ["Un caffè."]).functionHeading(in: functions) == "Ordering food and drink")
        #expect(say("say", answers: ["Un caffè."], label: "Ordering").functionHeading(in: functions) == "Ordering")
        #expect(say("say", answers: ["Un caffè."], function: "other").functionHeading(in: functions) == nil)
    }

    @Test func aChoiceBetweenFunctionsDoesNotNameTheAnswer() {
        #expect(say("choice", answers: ["Ordering food and drink"]).functionHeading(in: functions) == nil)
    }
}

@Suite struct PracticeBuilderTests {
    let drills = [
        drill("d1", .grammar, topic: "futuro-semplice", core: true, kind: "find"),
        drill("d2", .grammar, topic: "futuro-semplice", core: true),
        drill("d3", .grammar, topic: "articles"),
        drill("d4", .words, topic: "words", core: true),
        drill("d5", .words, topic: "words"),
        drill("d6", .verbs, topic: "futuro-semplice", core: true),
        drill("d7", .verbs, topic: "presente-indicativo"),
        drill("d8", .say, topic: "functions", core: true, kind: "roleplay"),
    ]

    func build(_ drills: [Drill], hasQuestions: Bool = false, introduces: [String] = ["futuro-semplice"],
               everyDrill: Bool = true) -> [PracticeSection] {
        PracticeBuilder.sections(drills: drills, hasQuestions: hasQuestions, introduces: introduces, everyDrill: everyDrill)
    }

    @Test func partsRunInOrderAfterTheQuestions() {
        let sections = build(drills, hasQuestions: true)
        #expect(sections.map(\.part) == [.questions, .words, .grammar, .verbs, .say])
        #expect(sections[2].drills.map(\.id) == ["d1", "d2", "d3"])
    }

    @Test func theFirstTimeUsesTheCoreDrills() {
        #expect(build(drills, everyDrill: false).flatMap(\.drills).map(\.id) == ["d4", "d1", "d2", "d6", "d8"])
    }

    @Test func aPartWithoutCoreDrillsStartsWithItsFirstTwo() {
        let plain = (1...4).map { drill("w\($0)", .words) }
        #expect(build(plain, introduces: [], everyDrill: false).map { $0.drills.map(\.id) } == [["w1", "w2"]])
    }

    @Test func aPartWithNothingIsLeftOut() {
        #expect(build([drill("g1", .grammar), drill("s1", .say)]).map(\.part) == [.grammar, .say])
        #expect(build([drill("s1", .say)], introduces: []).map(\.part) == [.say])
        #expect(build([], introduces: []).isEmpty)
    }

    @Test func aRuleWithoutDrillsStillHasItsPart() {
        let sections = build([drill("w1", .words), drill("v1", .verbs)])
        #expect(sections.map(\.part) == [.words, .grammar, .verbs])
        #expect(sections[1].drills.isEmpty && sections[1].rules(introduces: ["futuro-semplice"]) == ["futuro-semplice"])
    }

    @Test func thePointNeverComesBeforeGrammar() {
        let sections = build(drills + [drill("d9", .words, topic: "futuro-semplice")])
        #expect(sections.first { $0.part == .words }?.drills.map(\.id) == ["d4", "d5"])
        #expect(sections.first { $0.part == .verbs }?.drills.map(\.id) == ["d9", "d6", "d7"])
    }

    @Test func aMovedDrillMakesAVerbsPartWhenThereIsNone() {
        let sections = build([drill("w1", .words, topic: "futuro-semplice"), drill("g1", .grammar, topic: "futuro-semplice"),
                              drill("s1", .say)])
        #expect(sections.map(\.part) == [.grammar, .verbs, .say])
        #expect(sections[1].drills.map(\.id) == ["w1"])
    }

    @Test func drillsOfUnknownKindsAreLeftOut() {
        #expect(build([drill("d1", .words, kind: "speak"), drill("d2", .words)]).flatMap(\.drills).map(\.id) == ["d2"])
    }

    @Test func drillsFromOlderPacksAreGrammar() {
        let old = Drill(id: "d1", kind: "gap", recipe: "form", topic: "imperfetto", sentence: "s1", prompt: "")
        #expect(old.strandKind == .grammar && old.stableKey == "d1" && !old.isCore)
    }
}

@Suite struct GrammarRuleTests {
    let grammar = PracticeSection(part: .grammar, drills: [
        drill("g1", .grammar, topic: "passato-prossimo"), drill("g2", .grammar, topic: "passato-prossimo"),
        drill("g3", .grammar, topic: "futuro-semplice"), drill("g4", .grammar, topic: "articles", recycled: true),
    ])

    @Test func theIntroducedRuleIsExplainedWhateverTheDrillsAreOn() {
        #expect(grammar.rules(introduces: ["condizionale-presente"]) == ["condizionale-presente"])
        #expect(grammar.otherTopics(introduces: ["condizionale-presente"]) == ["passato-prossimo", "futuro-semplice"])
        #expect(grammar.otherTopics(introduces: ["futuro-semplice"]) == ["passato-prossimo"])
    }

    @Test func aTextThatIntroducesNothingExplainsWhatItDrills() {
        #expect(grammar.rules(introduces: []) == ["passato-prossimo", "futuro-semplice"])
        #expect(grammar.otherTopics(introduces: []).isEmpty)
        let review = PracticeSection(part: .grammar, drills: [drill("g1", .grammar, topic: "articles", recycled: true)])
        #expect(review.rules(introduces: []) == ["articles"])
    }

    @Test func otherPartsExplainNoRule() {
        let verbs = PracticeSection(part: .verbs, drills: [drill("v1", .verbs, topic: "imperfetto")])
        #expect(verbs.rules(introduces: ["imperfetto"]).isEmpty && verbs.otherTopics(introduces: []).isEmpty)
    }

    @Test func lookingUpARuleNeverGivesTheAnswerAway() {
        let topics: Set = ["imperfetto"]
        #expect(drill("v1", .verbs, topic: "imperfetto").lookupTopic(in: topics) == "imperfetto")
        #expect(drill("v2", .verbs, topic: "imperfetto", recipe: "form-identify").lookupTopic(in: topics) == nil)
        #expect(drill("w1", .words, topic: "words").lookupTopic(in: topics) == nil)
    }
}

@Suite struct PracticeRunTests {
    func run(finished: Set<PracticePart> = [], skipped: Set<PracticePart> = []) -> PracticeRun {
        let drills = [drill("w1", .words, topic: "words"), drill("v1", .verbs, topic: "futuro-semplice"),
                      drill("s1", .say, topic: "futuro-semplice"), drill("g1", .grammar, topic: "futuro-semplice")]
        let sections = PracticeBuilder.sections(drills: drills, hasQuestions: true, introduces: ["futuro-semplice"])
        return PracticeRun(sections: sections, introduces: ["futuro-semplice"], finished: finished, skipped: skipped)
    }

    @Test func startsAtTheFirstPartNeitherFinishedNorSkipped() {
        #expect(run().current?.part == .questions)
        #expect(run(finished: [.questions], skipped: [.words]).current?.part == .grammar)
    }

    @Test func isDoneOnceEveryPartWasFinishedOrSkipped() {
        var run = run(finished: [.questions, .words, .grammar])
        run.finish(.verbs)
        #expect(run.current?.part == .say)
        run.skip(.say)
        #expect(run.current == nil)
        #expect(run.finished == [.questions, .words, .grammar, .verbs] && run.skipped == [.say])
    }

    @Test func theGrammarPartIntroducesThePointItself() {
        #expect(!run().introducesPoint(.grammar) && !run().introducesPoint(.verbs))
    }

    @Test func whenGrammarIsSkippedTheNextPartOnThePointIntroducesIt() {
        var run = run(finished: [.questions, .words])
        run.skip(.grammar)
        #expect(run.introducesPoint(.verbs) && !run.introducesPoint(.say))
        // Verbs skipped too: the intro moves on to Say it. Finished, it was already given.
        var skippedToo = run
        skippedToo.skip(.verbs)
        #expect(skippedToo.introducesPoint(.say))
        run.finish(.verbs)
        #expect(!run.introducesPoint(.say))
    }
}

@Suite struct TextStepsTests {
    let parts: [PracticePart] = [.questions, .words, .grammar]
    /// Tuesday 2026-12-22, noon UTC.
    let now = Date(timeIntervalSince1970: 1_797_940_800)
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    func day(_ ago: Double) -> Date { now.addingTimeInterval(-ago * 86_400) }

    func record(_ step: TextStep, skipped: Bool = false, daysAgo: Double = 0, textID: String = "t") -> StepRecord {
        StepRecord(textID: textID, step: step, skipped: skipped, at: day(daysAgo))
    }

    func steps(_ records: [StepRecord] = [], parts: [PracticePart]? = nil, finishedAt: Date? = nil, hasBegun: Bool = false,
               answeredAt: Date? = nil, canTalk: Bool = false) -> TextSteps {
        TextSteps(textID: "t", records: records, parts: parts ?? self.parts, finishedAt: finishedAt, hasBegun: hasBegun,
                  answeredAt: answeredAt, canTalk: canTalk)
    }

    @Test func readingComesFirst() {
        #expect(steps().next == .startReading)
        #expect(steps(hasBegun: true).next == .continueReading)
        // Practised before it was read: reading is still next.
        #expect(steps([record(.words)]).next == .startReading)
    }

    @Test func thenEachPartOfPractise() {
        #expect(steps([record(.read)]).next == .practise(.questions))
        #expect(steps([record(.read)], answeredAt: now).next == .practise(.words))
        #expect(steps([record(.read), record(.words, skipped: true)], answeredAt: now).next == .practise(.grammar))
        let done = steps([record(.read), record(.words, skipped: true), record(.grammar)], answeredAt: now)
        #expect(done.next == .practiseAgain && done.isPractised)
        #expect(done.finished == [.questions, .grammar] && done.skipped == [.words])
    }

    @Test func thenTalkWhereItRuns() {
        let practised = [record(.read), record(.words), record(.grammar)]
        #expect(steps([record(.read)], canTalk: true).next == .practise(.questions))
        #expect(steps(practised, answeredAt: now, canTalk: true).next == .talk)
        let talked = practised + [record(.talk, daysAgo: 1)]
        #expect(steps(talked, answeredAt: now, canTalk: true).next == .talkAgain)
        #expect(steps(talked, answeredAt: now).next == .practiseAgain)
        #expect(steps(talked).talkLine(now: now, calendar: calendar) == "Yesterday" && steps().talkLine() == nil)
    }

    @Test func skippingEveryPartIsNotPractising() {
        let skipped = steps([record(.read)] + [.questions, .words, .grammar].map { record($0, skipped: true) })
        #expect(!skipped.isPractised && skipped.skipped.isEmpty && skipped.practiseLine() == nil)
        #expect(skipped.next == .practise(.questions))
    }

    @Test func aTextWithNothingToPractiseIsReadAgain() {
        let steps = steps([record(.read)], parts: [])
        #expect(steps.next == .readAgain && !steps.isPractised)
    }

    @Test func aTextReadOnAnotherDeviceIsRead() {
        let steps = steps(finishedAt: day(1))
        #expect(steps.isRead && steps.readLine(now: now, calendar: calendar) == "Yesterday")
    }

    @Test func onlyTheAnswersFinishTheQuestions() {
        #expect(steps([record(.questions)]).nextPart == .questions)
        #expect(steps([record(.questions, skipped: true)]).nextPart == .words)
        #expect(steps([record(.questions, skipped: true)], answeredAt: now).finished == [.questions])
    }

    @Test func aPartFinishedLaterIsNoLongerSkipped() {
        let steps = steps([record(.words, skipped: true, daysAgo: 1), record(.words)])
        #expect(steps.finished == [.words] && steps.skipped.isEmpty)
    }

    @Test func otherTextsDoNotCount() {
        #expect(!steps([record(.read, textID: "u")]).isRead)
    }

    @Test func linesSayWhen() {
        #expect(steps().readLine() == nil && steps().listenLine() == nil && steps().practiseLine() == nil)
        let twice = steps([record(.read, daysAgo: 9), record(.read, daysAgo: 2), record(.listen, daysAgo: 3)])
        #expect(twice.readLine(now: now, calendar: calendar) == "Twice, last on Sunday")
        #expect(twice.listenLine(now: now, calendar: calendar) == "On Saturday")
        let often = steps((0..<3).map { record(.read, daysAgo: Double($0)) })
        #expect(often.readLine(now: now, calendar: calendar) == "3 times, most recently today")
    }

    @Test func thePractiseLineCountsOnlyFinishedParts() {
        let some = steps([record(.words), record(.grammar, skipped: true)])
        #expect(some.practiseLine(now: now, calendar: calendar) == "1 of 3 parts done")
        let done = steps([record(.words, daysAgo: 6), record(.grammar, skipped: true, daysAgo: 6)], answeredAt: day(1))
        #expect(done.practiseLine(now: now, calendar: calendar) == "Finished on Wednesday")
    }

    @Test func timesAreAtLeastAMinute() {
        #expect(StepTime.reading(words: 20) == 1 && StepTime.listening(words: 400) == 3)
        let sections = [PracticeSection(part: .words, drills: (1...10).map { drill("w\($0)", .words) })]
        #expect(StepTime.practising(sections, questions: 4) == 6)
        #expect(StepTime.reviewing(cards: 1) == 1 && StepTime.reviewing(cards: 6) == 2)
        #expect(StepTime.phrase(1) == "about a minute" && StepTime.phrase(6) == "about 6 minutes")
    }
}

@Suite struct PatternGraderTests {
    @Test func expandsChoicesAndOptionalWords() {
        #expect(PatternGrader.expand("{Volentieri|Con piacere}!") == ["Volentieri!", "Con piacere!"])
        #expect(PatternGrader.expand("Credo di sì(, perché)?") == ["Credo di sì?", "Credo di sì, perché?"])
        #expect(PatternGrader.expand("{Ci vediamo|Vediamoci} (prima)").count == 4)
        #expect(PatternGrader.expand("(E) anche una brioche.") == ["anche una brioche.", "E anche una brioche."])
        #expect(PatternGrader.expand("{a|{b|c}d}") == ["a", "bd", "cd"])
    }

    @Test func aBrokenPatternAcceptsItself() {
        #expect(PatternGrader.expand("{a|b") == ["{a|b"])
    }

    @Test func gradesWithAccentTolerance() {
        let patterns = ["{Volentieri|Con piacere}! A che ora {comincia|inizia}?"]
        #expect(PatternGrader.grade("con piacere, a che ora inizia", patterns: patterns, german: false) == .correct)
        #expect(PatternGrader.grade("Volentieri! A che ora comincia?", patterns: patterns, german: false) == .correct)
        #expect(!PatternGrader.grade("Sì", patterns: patterns, german: false).isAccepted)
        #expect(PatternGrader.grade("Credo di si", patterns: ["Credo di sì"], german: false)
            == .accentSlip(expected: "Credo di sì"))
        #expect(PatternGrader.grade("Die Idee gefaellt mir", patterns: ["Die Idee gefällt mir!"], german: true)
            == .accentSlip(expected: "Die Idee gefällt mir!"))
    }
}

@Suite struct NewFormatGraderTests {
    @Test func findWantsEveryTargetAndNoOthers() {
        let targets = [DrillTarget(s: "s1", t: 2), DrillTarget(s: "s3", t: 0)]
        let d = Drill(id: "d1", kind: "find", recipe: "find-forms", topic: "futuro-semplice", sentence: "s1", prompt: "",
                      targets: targets)
        #expect(DrillGrader.grade(selection: Set(targets), for: d) == .correct)
        #expect(DrillGrader.grade(selection: [targets[0]], for: d) == .wrong(hint: "There's one more."))
        #expect(DrillGrader.grade(selection: Set(targets + [DrillTarget(s: "s1", t: 5)]), for: d)
            == .wrong(hint: "One of those isn't one."))
    }

    @Test func rowCellsAcceptAnyFormAndSlips() {
        let d = Drill(id: "d1", kind: "row", recipe: "tense-row", topic: "futuro-semplice", sentence: "s1", prompt: "")
        let cell = RowCell(p: "1s", label: "io", forms: ["porterò"], given: false)
        #expect(DrillGrader.grade("porterò", cell: cell, for: d) == .correct)
        #expect(DrillGrader.grade("portero", cell: cell, for: d) == .accentSlip(expected: "porterò"))
        #expect(!DrillGrader.grade("porterai", cell: cell, for: d).isAccepted)
        #expect(DrillGrader.grade("", cell: cell, for: d) == .wrong(hint: "Type an answer first."))
    }

    @Test func germanWordsKeepUmlautsByTheirLemma() {
        let d = Drill(id: "d1", kind: "gap", recipe: "word-recall", topic: "de:words", sentence: "s1", prompt: "",
                      answers: ["Küche"], lemma: "de:Küche:n")
        #expect(d.isGerman)
        #expect(DrillGrader.grade("kueche", for: d) == .accentSlip(expected: "Küche"))
        #expect(!DrillGrader.grade("kuche", for: d).isAccepted)
    }
}

@Suite struct RoleplayTests {
    let drill = Drill(id: "d1", kind: "roleplay", recipe: "roleplay", topic: "functions", sentence: "s1", prompt: "",
                      speaker: "Sara", other: "Chiara",
                      goals: [RoleplayGoal(id: "accept", label: "Accept")],
                      turns: [
                        RoleplayTurn(who: "Chiara", s: ["s1"]),
                        RoleplayTurn(who: "Sara", s: ["s2"], chips: ["Volentieri!", "Quanto costa?", "Un caffè."],
                                     answers: ["Volentieri!"], accept: ["{Volentieri|Con piacere}!"], goal: "accept"),
                        RoleplayTurn(who: "Chiara", s: ["s3"]),
                        RoleplayTurn(who: "Sara", s: ["s4"], chips: ["A venerdì!", "Ecco a lei.", "Tenga."],
                                     answers: ["A venerdì!"], accept: ["A venerdì!"]),
                      ])
    let lines = ["s1": "Vieni con me?", "s2": "Volentieri!", "s3": "Alle nove.", "s4": "A venerdì!"]

    func start() -> RoleplayState {
        let lines = self.lines
        return RoleplayState(drill: drill) { ids in ids.compactMap { lines[$0] }.joined(separator: " ") }
    }

    @Test func theOtherSideSpeaksFirst() {
        let state = start()
        #expect(state.transcript.map(\.text) == ["Vieni con me?"])
        #expect(state.current == 1 && state.chips(seed: "x").count == 3)
    }

    @Test func hitsReachGoalsAndEndFirstTry() {
        var state = start()
        state.pick("Volentieri!")
        #expect(state.reached == ["accept"])
        #expect(state.transcript.map(\.text) == ["Vieni con me?", "Volentieri!", "Alle nove."])
        state.say("a venerdi")
        #expect(state.isDone && state.outcome == .firstTry)
    }

    @Test func oneMissGivesAHintAndAnotherTry() {
        var state = start()
        state.pick("Quanto costa?")
        #expect(state.hint != nil && state.wrongChips == ["Quanto costa?"] && state.current == 1)
        state.say("Con piacere!")
        #expect(state.current == 3 && state.transcript[1].text == "Con piacere!")
        state.pick("A venerdì!")
        #expect(state.outcome == .afterHint)
    }

    @Test func twoMissesShowTheLineAndGoOn() {
        var state = start()
        state.pick("Quanto costa?")
        state.pick("Un caffè.")
        #expect(state.transcript[1] == RoleplayState.Line(who: "Sara", text: "Volentieri!", isLearner: true, shown: true))
        #expect(state.current == 3 && state.hint == nil && !state.reached.contains("accept"))
        state.reveal()
        #expect(state.isDone && state.outcome == .shown)
    }
}
