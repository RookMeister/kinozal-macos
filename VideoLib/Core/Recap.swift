import Foundation

/// «Итоги»: what a month, a year or all the time adds up to, counted from the journal of viewings.
/// Free of the database, so `scripts/tests` can check it.
struct Recap: Equatable, Sendable {
    enum Span: CaseIterable, Hashable, Sendable {
        case month, year, all

        /// What the arrows step by, and what the period covers.
        var unit: Calendar.Component { self == .month ? .month : .year }
    }

    /// One viewing in this app on this Mac, or a mark by hand.
    struct Play: Equatable, Sendable {
        let titleId: String
        let isSeries: Bool
        /// The season and episode; the same for every viewing of a film.
        let item: String
        /// Empty when it isn't known.
        let voice: String
        var end: Date
        var seconds: Double
        /// «Отметить просмотренным»: it stands for the whole film or episode.
        var isMark = false

        func at(_ end: Date) -> Play {
            var play = self
            play.end = end
            return play
        }
    }

    struct Share: Equatable, Sendable, Identifiable {
        let name: String
        let seconds: Double
        var id: String { name }
    }

    struct Bar: Equatable, Sendable, Identifiable {
        let date: Date
        let seconds: Double
        var id: Date { date }
    }

    private(set) var seconds: Double = 0
    private(set) var films = 0
    private(set) var series = 0
    private(set) var episodes = 0
    /// The title's number and its time, the longest first.
    private(set) var titles: [Share] = []
    private(set) var voices: [Share] = []
    private(set) var bars: [Bar] = []

    init(_ plays: [Play], calendar: Calendar = .current, bar: Calendar.Component) {
        var (byTitle, byVoice, byDate): ([String: Double], [String: Double], [Date: Double]) = ([:], [:], [:])
        var (films, series, episodes): (Set<String>, Set<String>, Set<[String]>) = ([], [], [])
        for play in plays {
            seconds += play.seconds
            byTitle[play.titleId, default: 0] += play.seconds
            if !play.voice.isEmpty { byVoice[play.voice, default: 0] += play.seconds }
            byDate[calendar.dateInterval(of: bar, for: play.end)?.start ?? play.end, default: 0] += play.seconds
            if play.isSeries {
                series.insert(play.titleId)
                episodes.insert([play.titleId, play.item])
            } else {
                films.insert(play.titleId)
            }
        }
        (self.films, self.series, self.episodes) = (films.count, series.count, episodes.count)
        titles = Self.sorted(byTitle)
        voices = Self.sorted(byVoice)
        bars = byDate.map { Bar(date: $0.key, seconds: $0.value) }.sorted { $0.date < $1.date }
    }

    /// How long was watched, as far as the journal knows: it keeps where a viewing got to, not each minute of it.
    static func seconds(position: Double, duration: Double, finished: Bool) -> Double {
        guard duration > 0 else { return max(0, position) }
        // Watched to the end: looking back into it since only moved the place.
        return finished ? duration : min(max(0, position), duration)
    }

    /// A mark adds only what wasn't played before it: ten minutes watched, then marked, are one viewing's time.
    static func withoutOverlaps(_ plays: [Play]) -> [Play] {
        var played: [[String]: Double] = [:]
        return plays.sorted { $0.end < $1.end }.map { play in
            let key = [play.titleId, play.item]
            var play = play
            let before = played[key] ?? 0
            played[key] = max(before, play.seconds)
            if play.isMark { play.seconds = max(0, play.seconds - before) }
            return play
        }
    }

    /// The journal's and the imported, of which only what this app hasn't watched to the end is left (`SameViewing.counted`).
    static func joined(journal: [Play], imported: [Play]) -> [Play] {
        (withoutOverlaps(journal) + imported).sorted { $0.end < $1.end }
    }

    static func sorted(_ seconds: [String: Double]) -> [Share] {
        seconds.map { Share(name: $0.key, seconds: $0.value) }.sorted { ($1.seconds, $0.name) < ($0.seconds, $1.name) }
    }

    /// A title's time goes to each of its genres.
    static func genres(_ titles: [Share], of genres: [String: [String]]) -> [Share] {
        var seconds: [String: Double] = [:]
        for title in titles {
            for genre in genres[title.name] ?? [] where !notGenres.contains(genre) { seconds[genre, default: 0] += title.seconds }
        }
        return sorted(seconds)
    }

    /// Where it was made, which the site keeps among the genres.
    private static let notGenres: Set<String> = ["Зарубежные", "Русские", "Наши", "Украинские"]

    // MARK: Periods

    /// What a bar of the chart stands for: over three years the months are too many.
    static func bar(_ span: Span, _ period: DateInterval, calendar: Calendar = .current) -> Calendar.Component {
        guard span != .month else { return .day }
        return span == .all && calendar.dateComponents([.month], from: period.start, to: period.end).month ?? 0 > 36 ? .year : .month
    }

    /// More than a day holds was marked in one go: that's no long day.
    static func longestDay(_ days: [Date: Double]) -> (day: Date, seconds: Double)? {
        days.filter { $0.value <= 86400 }.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { ($0.key, $0.value) }
    }

    /// The days of the period `day` is in; all the time is from the month of the first viewing through this one.
    static func period(_ span: Span, around day: Date, first: Date, now: Date, calendar: Calendar = .current) -> DateInterval {
        guard span == .all else { return calendar.dateInterval(of: span.unit, for: day) ?? DateInterval(start: day, duration: 0) }
        let start = calendar.dateInterval(of: .month, for: min(first, now))?.start ?? first
        let end = calendar.dateInterval(of: .month, for: now)?.end ?? now
        return DateInterval(start: start, end: max(start, end))
    }

    /// A step back or ahead, never before the first viewing nor past today: a step of a year keeps the month, which may
    /// be one of those.
    static func step(_ span: Span, from day: Date, by offset: Int, first: Date, now: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.date(byAdding: span.unit, value: offset, to: day) ?? day
        return max(min(day, now), min(first, now))
    }

    // MARK: Days

    /// The most days in a row with something watched.
    static func longestRun(_ days: Set<Date>, calendar: Calendar = .current) -> Int {
        var (best, run): (Int, Int) = (0, 0)
        var last: Date?
        for day in days.sorted() {
            run = last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) } == day ? run + 1 : 1
            best = max(best, run)
            last = day
        }
        return best
    }

    /// The period in whole weeks, a column each; nil for the days outside it.
    static func weeks(_ period: DateInterval, calendar: Calendar = .current) -> [[Date?]] {
        guard var day = calendar.dateInterval(of: .weekOfYear, for: period.start)?.start else { return [] }
        var weeks: [[Date?]] = []
        while day < period.end {
            var week: [Date?] = []
            for _ in 0 ..< 7 {
                week.append(day >= period.start && day < period.end ? day : nil)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return weeks }
                day = next
            }
            weeks.append(week)
        }
        return weeks
    }

    /// «12 ч 40 мин», «35 мин».
    static func time(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        let (hours, rest) = (minutes / 60, minutes % 60)
        return hours == 0 ? "\(rest) мин" : rest == 0 ? "\(hours) ч" : "\(hours) ч \(rest) мин"
    }
}
