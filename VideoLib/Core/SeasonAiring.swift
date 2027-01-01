import Foundation

/// КиноЗал: the site's schedule of a series from the season it's watched in, kept between launches: for «Скоро
/// выйдет», and for whether a season is over («Досмотреть» only says there's nothing more to play). The
/// site adds episodes to a season already on and moves their days, so it's read again (see `isOutdated`).
struct SeasonAiring: Codable, Hashable, Sendable {
    struct Episode: Codable, Hashable, Sendable {
        let season: Int
        let episode: Int
        let day: Date
        /// «Пилот»; nil when the site gives none.
        var name: String?

        var place: EpisodePlace { EpisodePlace(season: season, episode: episode) }
    }

    let season: Int
    /// The dated episodes of this season and the ones after it.
    let episodes: [Episode]
    /// When the site was last asked for it; nil in what earlier versions kept.
    var readAt: Date?

    /// Days an aired episode may take to reach the site (a voice-over still on its way).
    private static let arrivalDays = 30
    /// Days «Скоро выйдет» waits for an aired episode the site doesn't have yet.
    private static let lateDays = 7

    /// Whether to ask the site again: you're in another season, or it wasn't asked today.
    func isOutdated(season: Int, now: Date, calendar: Calendar = .current) -> Bool {
        season != self.season || readAt.map { $0 < calendar.startOfDay(for: now) } ?? true
    }

    /// Whether the season goes on after the episode you're on.
    func continues(after place: EpisodePlace, now: Date) -> Bool {
        guard place.season == season,
              let last = episodes.filter({ $0.season == season }).max(by: { $0.episode < $1.episode }),
              last.episode > place.episode
        else { return false }
        return now.timeIntervalSince(last.day) <= Double(Self.arrivalDays) * 86400
    }

    /// Whether the schedule has the season and nothing in it past the episode you're on.
    func ends(at place: EpisodePlace) -> Bool {
        guard place.season == season,
              let last = episodes.filter({ $0.season == season }).map(\.episode).max()
        else { return false }
        return last <= place.episode
    }

    /// What comes out from today on, past the episode you're on, by day.
    func upcoming(after place: EpisodePlace, now: Date, calendar: Calendar = .current) -> [EpisodeRelease] {
        let today = calendar.startOfDay(for: now)
        return EpisodeRelease.grouped(episodes.filter { $0.place > place && $0.day >= today })
    }

    /// What aired in the last days past the episode you're on (worth showing only when the site has nothing to play).
    func late(after place: EpisodePlace, now: Date, calendar: Calendar = .current) -> EpisodeRelease? {
        let today = calendar.startOfDay(for: now)
        guard let since = calendar.date(byAdding: .day, value: -Self.lateDays, to: today) else { return nil }
        return EpisodeRelease.grouped(episodes.filter { $0.place > place && $0.day >= since && $0.day < today }).first
    }
}

/// КиноЗал: the episodes of a season that come out on one day.
struct EpisodeRelease: Hashable, Sendable {
    let season: Int
    let episodes: ClosedRange<Int>
    let day: Date
    /// The episode's name, when it's one and can be read (not «相棒»).
    let name: String?

    /// «2 сезон, 11 серия», «3 сезон, 1–8 серии».
    var title: String {
        let numbers = episodes.count == 1 ? "\(episodes.lowerBound) серия" : "\(episodes.lowerBound)–\(episodes.upperBound) серии"
        return "\(season) сезон, \(numbers)"
    }

    static func grouped(_ episodes: [SeasonAiring.Episode]) -> [EpisodeRelease] {
        struct Key: Hashable { let day: Date, season: Int }
        return Dictionary(grouping: episodes) { Key(day: $0.day, season: $0.season) }
            .compactMap { key, episodes in
                guard let first = episodes.min(by: { $0.episode < $1.episode }), let last = episodes.max(by: { $0.episode < $1.episode }) else { return nil }
                return EpisodeRelease(season: key.season, episodes: first.episode ... last.episode, day: key.day, name: episodes.count == 1 ? first.name.flatMap { $0.contains(#/[A-Za-zА-Яа-яЁё0-9]/#) ? $0 : nil } : nil)
            }
            .sorted { ($0.day, $0.season) < ($1.day, $1.season) }
    }
}

/// КиноЗал: what stands in «Смотреть»'s place once the last episode out in the voice-over is watched: the next episode
/// and when it comes out.
struct NextEpisodeNote: Hashable, Sendable {
    /// «2 сезон, 5 серия выйдет 16 декабря».
    let text: String
    /// Under the pointer: more on it, where there is more to say.
    let hint: String

    /// Days an aired episode is still waited for in a voice-over; past that it isn't coming.
    private static let arrivalDays = 30

    /// `last`: the last episode out in the voice-over. `schedule`: the site's episodes, a nil day where it gives none.
    init(after last: EpisodePlace?, schedule: [EpisodePlace: Date?], now: Date, calendar: Calendar = .current) {
        let next = schedule
            .filter { place, day in
                guard let last, place > last else { return false }
                return day.map { ReleaseDay.daysLeft($0, now: now, calendar: calendar) >= -Self.arrivalDays } ?? true
            }
            .min { $0.key < $1.key }

        guard let next else {
            // The site's page doesn't say whether the series is over, so neither does this.
            text = "Новых серий пока нет"
            hint = "Последняя серия в этой озвучке просмотрена"
            return
        }
        let (season, episode) = (next.key.season, next.key.episode)
        guard let day = next.value else {
            text = "Ждём \(season) сезон, \(episode) серию"
            hint = "Дата выхода пока неизвестна"
            return
        }
        if ReleaseDay.daysLeft(day, now: now, calendar: calendar) >= 0 {
            text = "\(season) сезон, \(episode) серия выйдет \(ReleaseDay.inline(day, now: now, calendar: calendar))"
            hint = "Последняя серия в этой озвучке просмотрена"
        } else {
            text = "Ждём \(season) сезон, \(episode) серию"
            hint = "Вышла \(ReleaseDay.inline(day, now: now, calendar: calendar)), в этой озвучке ещё нет"
        }
    }
}

/// КиноЗал: a day as «Скоро выйдет» and the notifications say it.
enum ReleaseDay {
    private static let months = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"]
    private static let weekdays = ["воскресенье", "понедельник", "вторник", "среда", "четверг", "пятница", "суббота"]

    /// «26 ноября 2025» → that day; nil for anything else.
    static func parse(_ text: String, calendar: Calendar = .current) -> Date? {
        // By hand, as in `EpisodePlace`: a schedule has hundreds of them.
        let words = text.split(whereSeparator: \.isWhitespace)
        for index in words.indices.dropLast(2) {
            let (day, year) = (words[index].suffix(2), words[index + 2].prefix(4))
            guard let month = months.firstIndex(of: words[index + 1].lowercased()),
                  let day = Int(day.allSatisfy(\.isDigit) ? day : day.suffix(1)),
                  year.count == 4, year.allSatisfy(\.isDigit), let year = Int(year)
            else { continue }
            return calendar.date(from: DateComponents(year: year, month: month + 1, day: day))
        }
        return nil
    }

    /// «Сегодня», «Завтра», «Среда, 16 декабря», «5 января 2027» in another year.
    static func title(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
        switch daysLeft(day, now: now, calendar: calendar) {
        case 0: return "Сегодня"
        case 1: return "Завтра"
        default: break
        }
        guard calendar.component(.year, from: day) == calendar.component(.year, from: now) else {
            return "\(short(day, calendar: calendar)) \(calendar.component(.year, from: day))"
        }
        let weekday = weekdays[calendar.component(.weekday, from: day) - 1]
        return "\(weekday.prefix(1).uppercased())\(weekday.dropFirst()), \(short(day, calendar: calendar))"
    }

    /// A day gone by: «сегодня», «вчера», «11 декабря», «5 января 2025» in another year.
    static func past(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
        switch daysLeft(day, now: now, calendar: calendar) {
        case 0: return "сегодня"
        case -1: return "вчера"
        default: break
        }
        let year = calendar.component(.year, from: day)
        return short(day, calendar: calendar) + (year == calendar.component(.year, from: now) ? "" : " \(year)")
    }

    /// «17 мая 2024», whatever the year: among days to compare.
    static func full(_ day: Date, calendar: Calendar = .current) -> String {
        "\(short(day, calendar: calendar)) \(calendar.component(.year, from: day))"
    }

    /// «Вторник, 8 декабря 2026».
    static func long(_ day: Date, calendar: Calendar = .current) -> String {
        let weekday = weekdays[calendar.component(.weekday, from: day) - 1]
        return "\(weekday.prefix(1).uppercased())\(weekday.dropFirst()), \(full(day, calendar: calendar))"
    }

    /// Inside a line, a day gone by or ahead: «вчера», «сегодня», «завтра», «16 декабря», «5 января 2027».
    static func inline(_ day: Date, now: Date, calendar: Calendar = .current) -> String {
        daysLeft(day, now: now, calendar: calendar) == 1 ? "завтра" : past(day, now: now, calendar: calendar)
    }

    /// «16 декабря».
    static func short(_ day: Date, calendar: Calendar = .current) -> String {
        "\(calendar.component(.day, from: day)) \(months[calendar.component(.month, from: day) - 1])"
    }

    /// «через 4 дня»; nil for today, tomorrow and the past.
    static func countdown(_ day: Date, now: Date, calendar: Calendar = .current) -> String? {
        let days = daysLeft(day, now: now, calendar: calendar)
        guard days > 1 else { return nil }
        return "через \(days.counted("день", "дня", "дней"))"
    }

    static func daysLeft(_ day: Date, now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 0
    }
}

extension Int {
    /// «1 день», «2 дня», «11 дней».
    func counted(_ one: String, _ few: String, _ many: String) -> String {
        let (ten, hundred) = (self % 10, self % 100)
        let word = ten == 1 && hundred != 11 ? one : (2 ... 4).contains(ten) && !(12 ... 14).contains(hundred) ? few : many
        return "\(grouped) \(word)"
    }

    /// «14 254»; the space doesn't break.
    var grouped: String {
        let digits = String(magnitude)
        let groups = stride(from: digits.count, to: 0, by: -3).map { end in digits.prefix(end).suffix(end > 3 ? 3 : end) }.reversed()
        return (self < 0 ? "-" : "") + groups.joined(separator: "\u{A0}")
    }
}
