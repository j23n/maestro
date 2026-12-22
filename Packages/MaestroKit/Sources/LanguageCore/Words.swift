extension String {
    /// The words of a sentence as a dictionary looks them up. An elision keeps its apostrophe and splits
    /// from the word after it ("l'ho" is "l'" and "ho"); pieces of words ("-ung", "ge-") aren't words.
    public var words: [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var start: String.Index?
        func close(at end: String.Index) {
            if let s = start {
                let joinedBefore = s > startIndex && self[index(before: s)] == "-"
                let joinedAfter = end < endIndex && self[end] == "-"
                if !joinedBefore && !joinedAfter { out.append(s..<end) }
            }
            start = nil
        }
        for i in indices {
            let c = self[i]
            if c.isLetter {
                if start == nil { start = i }
            } else if c == "'" || c == "’", start != nil {
                close(at: index(after: i))
            } else {
                close(at: i)
            }
        }
        close(at: endIndex)
        return out
    }
}
