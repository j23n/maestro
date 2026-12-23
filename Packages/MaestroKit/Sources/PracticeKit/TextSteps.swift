import Foundation

/// Something the learner finished with a text, as `StepLog` stores it (HANDOFF.md 5.1).
public enum TextStep: String, Sendable, Hashable, CaseIterable {
    case read, listen, questions, words, grammar, verbs, say, talk

    public init(_ part: PracticePart) {
        self = switch part {
        case .questions: .questions
        case .words: .words
        case .grammar: .grammar
        case .verbs: .verbs
        case .say: .say
        }
    }

    /// The part of Practise it is; nil for Read, Listen and Talk.
    public var part: PracticePart? { PracticePart(rawValue: rawValue) }
}

/// One stored step: finished, or for a part of Practise, skipped.
public struct StepRecord: Sendable, Hashable {
    public let textID: String
    public let step: TextStep
    public let skipped: Bool
    public let at: Date

    public init(textID: String, step: TextStep, skipped: Bool = false, at: Date) {
        self.textID = textID
        self.step = step
        self.skipped = skipped
        self.at = at
    }
}

/// What the learner has done with one text, and what its page offers next (HANDOFF.md 3.11).
public struct TextSteps: Sendable, Hashable {
    /// What the button at the bottom of the text's page opens.
    public enum Next: Sendable, Hashable {
        case startReading, continueReading
        case practise(PracticePart)
        case talk
        case talkAgain, practiseAgain, readAgain
    }

    /// The parts of Practise the text has, in order.
    public let parts: [PracticePart]
    /// The parts finished at least once.
    public let finished: Set<PracticePart>
    /// The parts skipped and never finished. Empty when every part was: then nothing was practised.
    public let skipped: Set<PracticePart>
    /// When the text was read to the end, oldest first. A text read on another device has one date, `finishedAt`.
    public let reads: [Date]
    public let lastHeard: Date?
    /// When a part of Practise was last finished or skipped.
    public let lastPractised: Date?
    /// Whether the learner can talk about the text now: it has topics, and this device can reach the model.
    public let canTalk: Bool
    public let lastTalked: Date?
    private let hasBegun: Bool

    /// - Parameters:
    ///   - records: the text's steps; those of other texts are ignored.
    ///   - finishedAt: when the text was first read, on any device.
    ///   - hasBegun: whether some of the text was read.
    ///   - answeredAt: when the last of the text's questions was answered; nil while one has no answer. The
    ///     synced answers decide whether Questions is finished, whatever the records say.
    ///   - canTalk: whether Talk can be next.
    public init(textID: String, records: [StepRecord], parts: [PracticePart], finishedAt: Date?, hasBegun: Bool,
                answeredAt: Date?, canTalk: Bool = false) {
        let own = records.filter { $0.textID == textID }
        let practice = own.filter { $0.step.part != nil }
        var finished = Set(practice.filter { !$0.skipped && $0.step != .questions }.compactMap(\.step.part))
        if answeredAt != nil { finished.insert(.questions) }
        self.parts = parts
        self.finished = finished.intersection(parts)
        let skipped = Set(practice.filter(\.skipped).compactMap(\.step.part)).intersection(parts).subtracting(finished)
        self.skipped = skipped.count == parts.count ? [] : skipped
        let logged = own.filter { $0.step == .read }.map(\.at).sorted()
        reads = logged.isEmpty ? finishedAt.map { [$0] } ?? [] : logged
        lastHeard = own.filter { $0.step == .listen }.map(\.at).max()
        lastPractised = practice.map(\.at).max() ?? answeredAt
        self.canTalk = canTalk
        lastTalked = own.filter { $0.step == .talk }.map(\.at).max()
        self.hasBegun = hasBegun
    }

    public var isRead: Bool { !reads.isEmpty }

    /// The first part neither finished nor skipped.
    public var nextPart: PracticePart? { parts.first { !finished.contains($0) && !skipped.contains($0) } }

    /// Whether every part was finished or skipped.
    public var isPractised: Bool { !parts.isEmpty && nextPart == nil }

    /// Listen is optional, so it is never next.
    public var next: Next {
        if !isRead { return hasBegun ? .continueReading : .startReading }
        if let nextPart { return .practise(nextPart) }
        if canTalk { return lastTalked == nil ? .talk : .talkAgain }
        return parts.isEmpty ? .readAgain : .practiseAgain
    }

    // MARK: Lines

    /// "Yesterday", "Twice, last on Sunday"; nil before the text is read.
    public func readLine(now: Date = .now, calendar: Calendar = .current) -> String? {
        guard let last = reads.last else { return nil }
        let day = RelativeDay.phrase(for: last, now: now, calendar: calendar)
        guard reads.count > 1 else { return Self.capitalized(day) }
        let times = reads.count == 2 ? "Twice" : "\(reads.count) times"
        return day.hasPrefix("on ") ? "\(times), last \(day)" : "\(times), most recently \(day)"
    }

    /// "On Saturday"; nil before the text is heard.
    public func listenLine(now: Date = .now, calendar: Calendar = .current) -> String? {
        lastHeard.map { Self.capitalized(RelativeDay.phrase(for: $0, now: now, calendar: calendar)) }
    }

    /// "Yesterday"; nil before the first conversation.
    public func talkLine(now: Date = .now, calendar: Calendar = .current) -> String? {
        lastTalked.map { Self.capitalized(RelativeDay.phrase(for: $0, now: now, calendar: calendar)) }
    }

    /// "Finished on Wednesday" once Practise is done, "1 of 5 parts done" before; nil when nothing is done.
    /// Skipped parts don't count as done.
    public func practiseLine(now: Date = .now, calendar: Calendar = .current) -> String? {
        if isPractised, let lastPractised {
            return "Finished \(RelativeDay.phrase(for: lastPractised, now: now, calendar: calendar))"
        }
        return finished.isEmpty ? nil : "\(finished.count) of \(parts.count) parts done"
    }

    private static func capitalized(_ phrase: String) -> String {
        phrase.prefix(1).uppercased() + phrase.dropFirst()
    }
}

/// About how long a step takes, in whole minutes.
public enum StepTime {
    /// Words a learner reads in a minute, looking some up.
    static let wordsRead = 90
    /// Words the player speaks in a minute.
    static let wordsHeard = 130
    static let secondsPerDrill = 25
    static let secondsPerCard = 20
    /// A conversation's six answers, typed.
    public static let talking = 5

    public static func reading(words: Int) -> Int { minutes(Double(words) / Double(wordsRead)) }
    public static func listening(words: Int) -> Int { minutes(Double(words) / Double(wordsHeard)) }

    public static func practising(_ sections: [PracticeSection], questions: Int) -> Int {
        minutes(Double((sections.reduce(0) { $0 + $1.drills.count } + questions) * secondsPerDrill) / 60)
    }

    public static func reviewing(cards: Int, drills: Int = 0) -> Int {
        minutes(Double(cards * secondsPerCard + drills * secondsPerDrill) / 60)
    }

    /// "About a minute", "about 8 minutes" in a sentence.
    public static func phrase(_ minutes: Int) -> String {
        minutes <= 1 ? "about a minute" : "about \(minutes) minutes"
    }

    private static func minutes(_ value: Double) -> Int { max(1, Int(value.rounded())) }
}
