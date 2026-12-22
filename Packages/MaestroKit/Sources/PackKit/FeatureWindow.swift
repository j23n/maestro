import Foundation

/// When the library features a text. Most windows come back every year, such as `12-01..01-06`
/// (1 December to 6 January) or `easter-60..easter-47` (the weeks of Carnevale): each end is a month and
/// day, or a number of days from Easter Sunday, and a span whose end comes before its start runs over the
/// new year. A window for the news has full dates, such as `2027-03-01..2027-04-15`, and happens once.
/// Both ends are included.
public struct FeatureWindow: Sendable, Hashable, CustomStringConvertible {
    public enum Day: Sendable, Hashable {
        case fixed(month: Int, day: Int)
        case easter(offset: Int)
        /// A day of one year. Both ends of a window have one, or neither.
        case dated(year: Int, month: Int, day: Int)
    }

    public let start: Day
    public let end: Day

    public init(start: Day, end: Day) {
        self.start = start
        self.end = end
    }

    public init?(_ text: String) {
        let parts = text.components(separatedBy: "..")
        guard parts.count == 2, let start = Self.day(parts[0]), let end = Self.day(parts[1]) else { return nil }
        switch (start, end) {
        case (.dated(let y1, let m1, let d1), .dated(let y2, let m2, let d2)):
            guard (y1, m1, d1) <= (y2, m2, d2) else { return nil }
        case (.dated, _), (_, .dated): return nil
        default: break
        }
        self.init(start: start, end: end)
    }

    private static func day(_ text: String) -> Day? {
        if text.hasPrefix("easter") {
            let rest = text.dropFirst("easter".count)
            guard let sign = rest.first, sign == "+" || sign == "-", let n = Int(rest.dropFirst()) else { return nil }
            return .easter(offset: sign == "-" ? -n : n)
        }
        var md = text.split(separator: "-", omittingEmptySubsequences: false)
        var year: Int?
        if md.count == 3 {
            guard md[0].count == 4, let y = Int(md[0]), y > 0 else { return nil }
            year = y
            md.removeFirst()
        }
        guard md.count == 2, md.allSatisfy({ $0.count == 2 }), let month = Int(md[0]), let day = Int(md[1]),
              (1...12).contains(month), (1...monthDays[month - 1]).contains(day) else { return nil }
        guard let year else { return .fixed(month: month, day: day) }
        let isLeap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        guard isLeap || month != 2 || day != 29 else { return nil }
        return .dated(year: year, month: month, day: day)
    }

    /// Days in each month; 02-29 is allowed and, in other years, falls on 1 March.
    private static let monthDays = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

    public var description: String { "\(Self.text(start))..\(Self.text(end))" }

    private static func text(_ day: Day) -> String {
        switch day {
        case .fixed(let m, let d): String(format: "%02d-%02d", m, d)
        case .easter(let n): n < 0 ? "easter\(n)" : "easter+\(n)"
        case .dated(let y, let m, let d): String(format: "%04d-%02d-%02d", y, m, d)
        }
    }

    /// Whether the window holds the given date's day in the calendar's time zone. Windows are
    /// Gregorian dates, so only the calendar's time zone counts, not its identifier: a device set to
    /// the Buddhist or Islamic calendar still sees the winter texts in December.
    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let year = gregorian.component(.year, from: date)
        if case .dated = start {
            guard let first = self.date(of: start, year: year, gregorian),
                  let last = self.date(of: end, year: year, gregorian) else { return false }
            let today = gregorian.startOfDay(for: date)
            return first <= today && today <= last
        }
        guard let today = Self.ordinal(gregorian.startOfDay(for: date), gregorian),
              let first = resolve(start, year: year, gregorian), let last = resolve(end, year: year, gregorian)
        else { return false }
        if first <= last { return first <= today && today <= last }
        return today >= first || today <= last  // runs over the new year
    }

    /// The start of the window's last day, when the window holds the date; nil when it doesn't.
    public func end(from date: Date, calendar: Calendar = .current) -> Date? {
        guard contains(date, calendar: calendar) else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let today = gregorian.startOfDay(for: date)
        let year = gregorian.component(.year, from: date)
        return [year, year + 1].lazy.compactMap { self.date(of: end, year: $0, gregorian) }.first { $0 >= today }
    }

    /// Day of the year of one end of the window, in the given year.
    private func resolve(_ day: Day, year: Int, _ calendar: Calendar) -> Int? {
        date(of: day, year: year, calendar).flatMap { Self.ordinal($0, calendar) }
    }

    /// The start of one end's day, in the given year unless it has its own.
    private func date(of day: Day, year: Int, _ calendar: Calendar) -> Date? {
        switch day {
        case .fixed(let month, let d):
            return calendar.date(from: DateComponents(year: year, month: month, day: d))
        case .easter(let offset):
            let e = Self.easter(year: year)
            return calendar.date(from: DateComponents(year: year, month: e.month, day: e.day))
                .flatMap { calendar.date(byAdding: .day, value: offset, to: $0) }
        case .dated(let y, let month, let d):
            return calendar.date(from: DateComponents(year: y, month: month, day: d))
        }
    }

    private static func ordinal(_ date: Date, _ calendar: Calendar) -> Int? {
        calendar.ordinality(of: .day, in: .year, for: date)
    }

    /// Easter Sunday in the Gregorian calendar (the anonymous Gregorian algorithm).
    public static func easter(year: Int) -> (month: Int, day: Int) {
        let a = year % 19, b = year / 100, c = year % 100
        let d = b / 4, e = b % 4
        let f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = (h + l - 7 * m + 114) % 31 + 1
        return (month, day)
    }
}
