import Foundation
import Testing
@testable import PracticeKit

@Suite struct RecentTextsTests {
    let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }()

    func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86_400) }

    @Test func theLastOpenedComesFirst() {
        let texts = [OpenedText(id: "old", openedAt: day(1), readAt: day(1)), OpenedText(id: "read", openedAt: day(9), readAt: day(9)),
                     OpenedText(id: "now", openedAt: day(10), readAt: nil), OpenedText(id: "left", openedAt: day(2), readAt: nil)]
        let found = RecentTexts.list(texts, limit: 3, now: day(10), calendar: calendar)
        #expect(found.map(\.id) == ["now", "read", "left"])
        #expect(found.map(\.line) == ["reading now", "read yesterday", "begun last week"])
        #expect(RecentTexts.list([], limit: 3).isEmpty)
    }
}
