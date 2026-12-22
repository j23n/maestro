import Foundation

/// A run of a grammar page's prose: text, or an example sentence with its English.
///
/// The pages write an example as `*Era tardi e pioveva.* (It was late and it was raining.)`. Only full
/// sentences are examples of their own; words and forms in italics (`*vado* (I go)`) stay in the text.
public enum GrammarSegment: Sendable, Hashable {
    /// Inline Markdown.
    case text(String)
    /// The sentence, as inline Markdown (it may have a bold word), and its English.
    case example(String, english: String)

    public static func split(_ markdown: String) -> [GrammarSegment] {
        var out: [GrammarSegment] = []
        var text = ""
        func flush() {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            // What an example leaves behind may be only punctuation.
            if trimmed.contains(where: { $0.isLetter || $0.isNumber }) { out.append(.text(trimmed)) }
            text = ""
        }
        var rest = Substring(markdown)
        while let (before, italic, after) = nextItalic(in: rest) {
            text += before
            if let last = italic.last, ".!?".contains(last), let (english, following) = parenthesis(at: after) {
                flush()
                out.append(.example(String(italic), english: english))
                rest = following
            } else {
                text += "*\(italic)*"
                rest = after
            }
        }
        text += rest
        flush()
        return out
    }

    /// The first `*…*` span, which may hold `**bold**`; bold outside italics is skipped.
    private static func nextItalic(in s: Substring) -> (before: Substring, italic: Substring, after: Substring)? {
        func run(at i: Substring.Index) -> Int { s[i...].prefix { $0 == "*" }.count }
        var i = s.startIndex
        while let star = s[i...].firstIndex(of: "*") {
            let stars = run(at: star)
            let open = s.index(star, offsetBy: stars)
            guard stars == 1 else {
                i = open
                continue
            }
            var j = open
            while let next = s[j...].firstIndex(of: "*") {
                let count = run(at: next)
                // Three close a bold word and the italics around it.
                if count != 2 {
                    let close = s.index(next, offsetBy: count - 1)
                    return (s[..<star], s[open..<close], s[s.index(after: close)...])
                }
                j = s.index(next, offsetBy: 2)
            }
            return nil
        }
        return nil
    }

    /// The text of a parenthesis right after an example, which may hold another.
    private static func parenthesis(at s: Substring) -> (String, Substring)? {
        let trimmed = s.drop { $0 == " " }
        guard trimmed.first == "(" else { return nil }
        var depth = 0
        for i in trimmed.indices {
            if trimmed[i] == "(" { depth += 1 }
            if trimmed[i] == ")" { depth -= 1 }
            if depth == 0 {
                return (String(trimmed[trimmed.index(after: trimmed.startIndex)..<i]), trimmed[trimmed.index(after: i)...])
            }
        }
        return nil
    }
}
