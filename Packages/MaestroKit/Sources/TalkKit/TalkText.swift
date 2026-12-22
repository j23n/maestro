import PackKit

/// The text a conversation is about, as the model gets it.
public struct TalkText: Sendable, Hashable {
    public let title: String
    public let level: String
    public let body: String

    public init(title: String, level: String, body: String) {
        self.title = title
        self.level = level
        self.body = body
    }

    /// A line for each block, with its speaker.
    public init(_ text: ReadingText) {
        let lines = text.blocks.map { block in block.speaker.map { "\($0): \(block.text)" } ?? block.text }
        self.init(title: text.title, level: text.level, body: lines.joined(separator: "\n"))
    }
}
