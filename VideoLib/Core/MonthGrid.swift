import Foundation

/// A month as a calendar shows it: weeks from Monday, always six of them, so the window keeps its height. Free of the app,
/// so `scripts/tests` can check it.
struct MonthGrid: Equatable, Sendable {
    static let weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
    static let months = ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"]
    static let firstYear = 2012

    /// The month's first day.
    let start: Date
    /// 42 of them; nil: of another month.
    let days: [Date?]

    init(of date: Date, calendar: Calendar = .current) {
        let month = calendar.dateComponents([.year, .month], from: date)
        start = calendar.date(from: month) ?? date
        // Sunday is 1 for the calendar.
        let before = (calendar.component(.weekday, from: start) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let start = start
        days = (0 ..< 42).map { cell in
            let day = cell - before
            return (0 ..< count).contains(day) ? calendar.date(byAdding: .day, value: day, to: start) : nil
        }
    }

    /// «Декабрь 2026».
    func title(_ calendar: Calendar = .current) -> String {
        "\(Self.months[calendar.component(.month, from: start) - 1]) \(calendar.component(.year, from: start))"
    }

    /// The first of a month so many later; nil: there's nothing to choose in it.
    func moved(_ months: Int, now: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(byAdding: .month, value: months, to: start).flatMap { Self.isAvailable(month: $0, now: now, calendar: calendar) ? $0 : nil }
    }

    static func isAvailable(month start: Date, now: Date, calendar: Calendar = .current) -> Bool {
        start <= now && calendar.component(.year, from: start) >= firstYear
    }

    static func isAvailable(_ day: Date, now: Date, calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: day) <= now && calendar.component(.year, from: day) >= firstYear
    }

    /// The arrows: so many days on, no further than there's something to choose.
    static func moved(_ day: Date, by days: Int, now: Date, calendar: Calendar = .current) -> Date {
        guard let new = calendar.date(byAdding: .day, value: days, to: day) else { return day }
        if isAvailable(new, now: now, calendar: calendar) { return new }
        return days > 0 && day < now ? now : day
    }
}
