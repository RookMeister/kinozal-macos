import Foundation

/// The file MyShows gives («Профиль» → export): the series, the episodes watched and the films. Free of the app, so
/// `scripts/tests` can check it.
struct MyShowsFile: Equatable, Sendable {
    enum Failure: Error, Equatable { case notMyShows }

    struct Title: Equatable, Sendable {
        /// The same in every export: a repeated import finds its own lines.
        var key: String
        let isSeries: Bool
        let name: String
        let status: String
        let rating: Double?
        /// Of an episode or the film; 0 when not known.
        let minutes: Double
        /// Episodes still to watch.
        let left: Int?
        /// When the film was watched, «2026-12-25»; empty when it wasn't, and for a series.
        let day: String
    }

    struct Episode: Equatable, Sendable {
        var key: String
        var titleKey: String
        var season: String
        /// Empty for a special without a number.
        var episode: String
        let name: String
        let day: String
        let rating: Double?
    }

    private(set) var titles: [Title]
    private(set) var episodes: [Episode]

    mutating func change(_ change: (inout Episode) -> Void) { for index in episodes.indices { change(&episodes[index]) } }
    mutating func add(_ more: [Title]) { titles += more }

    static let planned = "Буду смотреть"
    private static let watching = "Смотрю"

    // MARK: Reading

    init(_ data: Data) throws { try self.init(Spreadsheet(data)) }

    init(_ book: Spreadsheet) throws {
        let series = try Table(book, "Сериалы", needs: ["Название"])
        let watched = try Table(book, "Эпизоды", needs: ["Сериал", "Сезон", "Эпизод", "Дата просмотра"])
        let films = try Table(book, "Фильмы", needs: ["Название", "Дата просмотра"])
        guard series != nil || watched != nil || films != nil else { throw Failure.notMyShows }

        // The series, with how many episodes each says were watched.
        var shows: [String: [(title: Title, count: Int)]] = [:]
        var order: [String] = []
        for row in series?.rows ?? [] {
            let name = row["Название"].text
            guard !name.isEmpty else { continue }
            if shows[name] == nil { order.append(name) }
            shows[name, default: []].append((Title(
                key: "", isSeries: true, name: name, status: row["Статус"].text, rating: row["Оценка"].number,
                minutes: Self.minutes(row["Длительность серии, мин."]), left: row["Осталось эпизодов"].number.flatMap { Int(exactly: $0) }, day: ""
            ), row["Просмотрено эпизодов"].number.flatMap { Int(exactly: $0) } ?? 0))
        }

        var lines: [String: [Episode]] = [:]
        for row in watched?.rows ?? [] {
            let (name, day) = (row["Сериал"].text, Self.day(row["Дата просмотра"]))
            guard !name.isEmpty, !day.isEmpty else { continue }
            if shows[name] == nil {
                order.append(name)
                shows[name] = [(Title(key: "", isSeries: true, name: name, status: Self.watching, rating: nil, minutes: 0, left: nil, day: ""), 0)]
            }
            lines[name, default: []].append(Episode(
                key: "", titleKey: "", season: row["Сезон"].text, episode: row["Эпизод"].text, name: row["Название"].text, day: day, rating: row["Оценка"].number
            ))
        }

        titles = []
        episodes = []
        for name in order {
            let same = shows[name] ?? []
            let parts = Self.parts(lines[name] ?? [], counts: same.map(\.count))
            // Namesakes in the order they were first watched: that never changes, their order in the file does.
            let sorted = zip(same.map(\.title), parts).sorted { ($0.1.map(\.day).min() ?? "~") < ($1.1.map(\.day).min() ?? "~") }
            for (index, (title, part)) in sorted.enumerated() {
                var title = title
                title.key = Self.key("series", name, index)
                titles.append(title)
                var seen: [String: Int] = [:]
                for var line in part {
                    // A special goes by its name.
                    let base = "\(title.key)|\(line.season)|\(line.episode)" + (line.episode.isEmpty ? "|\(line.name)" : "")
                    let times = seen[base, default: 0]
                    seen[base] = times + 1
                    line.key = times == 0 ? base : "\(base)#\(times + 1)"
                    line.titleKey = title.key
                    episodes.append(line)
                }
            }
        }

        var movies: [String: [Title]] = [:]
        var movieOrder: [String] = []
        for row in films?.rows ?? [] {
            let name = row["Название"].text
            guard !name.isEmpty else { continue }
            if movies[name] == nil { movieOrder.append(name) }
            movies[name, default: []].append(Title(
                key: "", isSeries: false, name: name, status: row["Статус"].text, rating: row["Оценка"].number,
                minutes: Self.minutes(row["Длительность фильма, мин."]), left: nil, day: Self.day(row["Дата просмотра"])
            ))
        }
        for name in movieOrder {
            let sorted = (movies[name] ?? []).sorted { ($0.day.isEmpty ? "~" : $0.day, $0.minutes) < ($1.day.isEmpty ? "~" : $1.day, $1.minutes) }
            for (index, var film) in sorted.enumerated() {
                film.key = Self.key("film", name, index)
                titles.append(film)
            }
        }
    }

    private static func key(_ kind: String, _ name: String, _ index: Int) -> String { index == 0 ? "\(kind)|\(name)" : "\(kind)|\(name)#\(index + 1)" }

    /// The episodes of namesakes come under one name, each series' own from the last to the first: a step up is where the
    /// next one starts. Which is whose, their counts tell.
    static func parts(_ lines: [Episode], counts: [Int]) -> [[Episode]] {
        guard counts.count > 1 else { return [lines] }
        var parts: [[Episode]] = [[]]
        var last: (Int, Int)?
        for line in lines {
            if let season = Int(line.season), let episode = Int(line.episode) {
                if let last, (season, episode) >= last { parts.append([]) }
                last = (season, episode)
            }
            parts[parts.count - 1].append(line)
        }
        // Not as expected: nothing is lost, the rest goes with the last one.
        while parts.count > counts.count { let extra = parts.removeLast(); parts[parts.count - 1] += extra }
        var given = [[Episode]](repeating: [], count: counts.count)
        var free = Set(counts.indices)
        for part in parts.filter({ !$0.isEmpty }).sorted(by: { $0.count > $1.count }) {
            let numbered = part.count { !$0.episode.isEmpty }
            guard let index = free.min(by: { (abs(counts[$0] - numbered), $0) < (abs(counts[$1] - numbered), $1) }) else { break }
            free.remove(index)
            given[index] = part
        }
        return given
    }

    private static func minutes(_ cell: Spreadsheet.Cell) -> Double { min(max(cell.number ?? 0, 0), 6000) }

    /// «2026-12-25»; a file saved again by Excel has the number of days since 1899.
    private static func day(_ cell: Spreadsheet.Cell) -> String {
        if case let .number(days) = cell {
            guard (1 ..< 200_000).contains(days) else { return "" }
            let date = Date(timeIntervalSince1970: (days.rounded(.down) - 25569) * 86400)
            return date.formatted(.iso8601.year().month().day())
        }
        let text = cell.text.trimmingCharacters(in: .whitespaces)
        guard let match = text.prefixMatch(of: #/(\d{4})-(\d{2})-(\d{2})/#), let month = Int(match.2), let day = Int(match.3),
              (1 ... 12).contains(month), (1 ... 31).contains(day) else { return "" }
        return String(match.0)
    }

    /// Noon of that day: the time isn't known.
    static func date(_ day: String, calendar: Calendar = .current) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// A sheet by its headers: their order may change.
    private struct Table {
        struct Row {
            let cells: [Spreadsheet.Cell]
            let columns: [String: Int]

            subscript(_ name: String) -> Spreadsheet.Cell {
                guard let column = columns[name.lowercased()], cells.indices.contains(column) else { return .empty }
                return cells[column]
            }
        }

        let rows: [Row]

        /// nil when there's no such sheet.
        init?(_ book: Spreadsheet, _ name: String, needs: [String]) throws {
            guard let sheet = book.sheets.first(where: { $0.name == name }) else { return nil }
            var columns: [String: Int] = [:]
            for (index, cell) in (sheet.rows.first ?? []).enumerated() { columns[cell.text.trimmingCharacters(in: .whitespaces).lowercased()] = index }
            guard needs.allSatisfy({ columns[$0.lowercased()] != nil }) else { throw Failure.notMyShows }
            rows = sheet.rows.dropFirst().map { Row(cells: $0, columns: columns) }
        }
    }

    // MARK: Finding on the site

    /// MyShows tells namesakes by what's in brackets: «Name (US)», «Name (2011)». The site's names don't have it.
    struct Name: Equatable, Sendable {
        let base: String
        private(set) var year: Int?
        /// As the site writes it: «США».
        private(set) var country: String?
        var isQualified: Bool { year != nil || country != nil }

        init(_ name: String) {
            guard let match = name.wholeMatch(of: #/(.+?)\s*\((\d{4}|[A-Z]{2})\)\s*/#) else { base = name; return }
            let mark = String(match.2)
            if let number = Int(mark), (1900 ... 2100).contains(number) {
                year = number
            } else if let known = Self.countries[mark] {
                country = known
            } else {
                base = name
                return
            }
            base = String(match.1)
        }

        private static let countries = [
            "US": "США", "UK": "Великобритания", "GB": "Великобритания", "JP": "Япония", "KR": "Корея", "CN": "Китай", "TW": "Тайвань",
            "TH": "Таиланд", "IN": "Индия", "AU": "Австралия", "NZ": "Новая Зеландия", "CA": "Канада", "FR": "Франция", "DE": "Германия",
            "AT": "Австрия", "CH": "Швейцария", "ES": "Испания", "PT": "Португалия", "IT": "Италия", "SE": "Швеция", "NO": "Норвегия",
            "DK": "Дания", "FI": "Финляндия", "IS": "Исландия", "NL": "Нидерланды", "BE": "Бельгия", "IE": "Ирландия", "PL": "Польша",
            "CZ": "Чехия", "TR": "Турция", "IL": "Израиль", "BR": "Бразилия", "MX": "Мексика", "AR": "Аргентина", "RU": "Россия", "UA": "Украина",
        ]
    }

    /// Days since 1970 of «2026-12-25»: to tell how far apart two are.
    static func number(_ day: String) -> Int? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let year = parts[1] <= 2 ? parts[0] - 1 : parts[0]
        let (era, ofEra) = (year / 400, year % 400)
        let ofYear = (153 * (parts[1] + (parts[1] > 2 ? -3 : 9)) + 2) / 5 + parts[2] - 1
        return era * 146_097 + ofEra * 365 + ofEra / 4 - ofEra / 100 + ofYear - 719_468
    }

    /// Names alike but for the case, accents and punctuation.
    static func plain(_ name: String) -> String {
        String(String.UnicodeScalarView(name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
            .replacing("&", with: "and").unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    /// The site may write several names: «Name / Other name».
    static func isName(_ name: String, among names: String?) -> Bool {
        let plain = plain(name)
        guard !plain.isEmpty, let names else { return false }
        return Self.plain(names) == plain || names.components(separatedBy: " / ").contains { Self.plain($0) == plain }
    }
}
