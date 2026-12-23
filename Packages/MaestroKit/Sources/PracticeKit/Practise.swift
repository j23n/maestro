import Foundation
import PackKit

/// A part of Practise, in the order the parts run (HANDOFF.md 3.9).
public enum PracticePart: String, Sendable, Hashable, CaseIterable, Identifiable {
    case questions, words, grammar, verbs, say

    public var id: String { rawValue }

    /// The strand of the text's drills the part runs; nil for the comprehension questions.
    public var strand: Strand? {
        switch self {
        case .questions: nil
        case .words: .words
        case .grammar: .grammar
        case .verbs: .verbs
        case .say: .say
        }
    }

    public var title: String {
        switch self {
        case .questions: "Questions"
        case .words: "Words"
        case .grammar: "Grammar"
        case .verbs: "Verbs"
        case .say: "Say it"
        }
    }
}

extension Drill {
    /// The function a Say it drill is about, to show above it; nil when that's the answer, as in "What is she
    /// doing here?".
    public func functionHeading(in functions: [TextFunction]) -> String? {
        guard let name = label ?? functions.first(where: { $0.id == function })?.name,
              !(answers ?? []).contains(name) else { return nil }
        return name
    }
}

/// What a text has for one part: its drills, or none for Questions.
public struct PracticeSection: Sendable, Hashable, Identifiable {
    public let part: PracticePart
    public let drills: [Drill]

    public var id: PracticePart { part }

    public init(part: PracticePart, drills: [Drill]) {
        self.part = part
        self.drills = drills
    }
}

/// Builds Practise from a text's drills (HANDOFF.md 3.9). Pure, so every device builds the same one.
///
/// A drill on a form of the grammar point the text introduces never comes before the Grammar part:
/// one in the Words part moves to Verbs.
public enum PracticeBuilder {
    /// The parts a text has something for. The first time through uses each part's `core` drills, or its
    /// first two when none is; `everyDrill` uses them all.
    public static func sections(drills: [Drill], hasQuestions: Bool, introduces: [String],
                                everyDrill: Bool = false) -> [PracticeSection] {
        var byStrand: [Strand: [Drill]] = [:]
        for drill in drills where drill.format != nil { byStrand[drill.strandKind, default: []].append(drill) }

        var plan: [(part: PracticePart, drills: [Drill])] = []
        for part in PracticePart.allCases {
            guard let strand = part.strand else { continue }
            let own = byStrand[strand] ?? []
            let chosen = everyDrill ? own : firstTime(own)
            if !chosen.isEmpty { plan.append((part, chosen)) }
        }

        let introduced = Set(introduces)
        if let words = plan.firstIndex(where: { $0.part == .words }) {
            let moved = plan[words].drills.filter { introduced.contains($0.topic) }
            if !moved.isEmpty {
                plan[words].drills.removeAll { introduced.contains($0.topic) }
                if let verbs = plan.firstIndex(where: { $0.part == .verbs }) {
                    plan[verbs].drills = moved + plan[verbs].drills
                } else {
                    plan.insert((.verbs, moved), at: plan.firstIndex { $0.part == .say } ?? plan.count)
                }
            }
        }
        let sections = plan.filter { !$0.drills.isEmpty }.map { PracticeSection(part: $0.part, drills: $0.drills) }
        return (hasQuestions ? [PracticeSection(part: .questions, drills: [])] : []) + sections
    }

    public static func sections(for text: ReadingText, introduces: [String], everyDrill: Bool = false) -> [PracticeSection] {
        sections(drills: text.practice, hasQuestions: !text.questions.isEmpty, introduces: introduces, everyDrill: everyDrill)
    }

    static func firstTime(_ drills: [Drill]) -> [Drill] {
        let core = drills.filter(\.isCore)
        return core.isEmpty ? Array(drills.prefix(2)) : core
    }
}

/// Where the learner is in a text's Practise: which parts are finished or skipped, and which is next.
public struct PracticeRun: Sendable, Hashable {
    public let sections: [PracticeSection]
    public private(set) var finished: Set<PracticePart>
    public private(set) var skipped: Set<PracticePart>
    private let introduces: Set<String>

    public init(sections: [PracticeSection], introduces: [String], finished: Set<PracticePart> = [],
                skipped: Set<PracticePart> = []) {
        self.sections = sections
        self.introduces = Set(introduces)
        self.finished = finished
        self.skipped = skipped.subtracting(finished)
    }

    /// The first part neither finished nor skipped; nil once Practise is done.
    public var current: PracticeSection? {
        sections.first { !finished.contains($0.part) && !skipped.contains($0.part) }
    }

    public mutating func finish(_ part: PracticePart) {
        finished.insert(part)
        skipped.remove(part)
    }

    public mutating func skip(_ part: PracticePart) {
        if !finished.contains(part) { skipped.insert(part) }
    }

    /// Whether a part opens with the intro of the grammar point the text introduces, because it drills the
    /// point and the Grammar part, which would have introduced it, was skipped or isn't there.
    public func introducesPoint(_ part: PracticePart) -> Bool {
        let grammar = sections.firstIndex { $0.part == .grammar }
        if let grammar, !skipped.contains(sections[grammar].part) { return false }
        let after = grammar.map { sections.dropFirst($0 + 1) } ?? sections[...]
        return after.first { !skipped.contains($0.part) && $0.drills.contains { introduces.contains($0.topic) } }?.part == part
    }
}

// MARK: Outcomes and review

/// One stored outcome of a drill.
public struct DrillRecord: Sendable, Hashable {
    public let textID: String
    public let drillKey: String
    public let outcome: Outcome
    public let at: Date

    public init(textID: String, drillKey: String, outcome: Outcome, at: Date) {
        self.textID = textID
        self.drillKey = drillKey
        self.outcome = outcome
        self.at = at
    }
}
