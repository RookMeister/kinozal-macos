import Foundation

/// How much there is in «История». A title counts once, however many of its episodes there are; so does an episode
/// watched twice.
struct HistoryCounts: Equatable, Sendable {
    struct Line: Hashable, Sendable {
        let titleId: String
        let isSeries: Bool
        /// Which episode of the title.
        let item: String
    }

    private(set) var viewings = 0
    private(set) var series = 0
    private(set) var episodes = 0
    private(set) var films = 0

    init(_ lines: [Line] = []) {
        viewings = lines.count
        episodes = Set(lines.filter(\.isSeries)).count
        series = Set(lines.lazy.filter(\.isSeries).map(\.titleId)).count
        films = Set(lines.lazy.filter { !$0.isSeries }.map(\.titleId)).count
    }

    var titles: Int { series + films }

    /// «14 254 просмотра · 338 сериалов · 288 фильмов», without what there's none of.
    var text: String? {
        ImportText.list(viewings > 0 ? viewings.counted("просмотр", "просмотра", "просмотров") : nil, ImportText.series(series), ImportText.films(films), by: " · ")
    }

    var seriesText: String? {
        ImportText.list(ImportText.series(series), episodes > 0 ? episodes.counted("серия", "серии", "серий") : nil, by: " · ")
    }

    var filmsText: String? { ImportText.films(films) }
}

/// What «История» says of an import. What there's none of isn't mentioned. Free of the app, so `scripts/tests` can check it.
enum ImportText {
    /// «14 серий, 2 фильма»; nil with nothing watched.
    static func watched(episodes: Int, films: Int) -> String? {
        list(episodes > 0 ? episodes.counted("серия", "серии", "серий") : nil, films > 0 ? films.counted("фильм", "фильма", "фильмов") : nil, by: ", ")
    }

    // MARK: What the site has

    /// «Сверить с сайтом?» nil: there's nothing to ask about.
    static func check(series: Int, films: Int, minutes: Int) -> String? {
        guard let titles = list(self.series(series), self.films(films), by: " и ") else { return nil }
        return "КиноЗал поищет на сайте \(titles) и покажет, чего там нет. Ни на сайте, ни в «Истории» при этом ничего не изменится: добавится только то, что вы потом отметите. Спрашиваем сайт редко, чтобы он не закрыл доступ, поэтому это займёт примерно \(time(minutes)). Остановить можно в любой момент."
    }

    /// «Сверено 120 из 626 · осталось примерно 5 ч».
    static func checked(_ done: Int, of total: Int, minutes: Int? = nil) -> String {
        "Сверено \(done.grouped) из \(total.grouped)" + (minutes.map { " · осталось примерно \(time($0))" } ?? "")
    }

    /// «Перерыв, чтобы не перегружать сайт, до 0:09».
    static func pause(_ reason: ImportPace.Reason, until: Date, now: Date, calendar: Calendar = .current) -> String {
        "\(reason.text), до \(moment(until, now: now, calendar: calendar))"
    }

    /// In a window, where nobody waits for it.
    static func later(_ reason: ImportPace.Reason, until: Date?, now: Date, calendar: Calendar = .current) -> String {
        "\(reason.text). Попробуйте " + (until.map { "после \(moment($0, now: now, calendar: calendar))." } ?? "позже.")
    }

    static func stopped(_ reason: ImportPace.Reason) -> String { "Остановилось. \(reason.text). Можно продолжить позже" }

    /// The site refused: it goes on by a press, and not before then.
    static func closed(until: Date, now: Date, calendar: Calendar = .current) -> String {
        "Сайт отказал в доступе. Сверка остановлена, проверенное сохранено" + (until > now ? ". Продолжить можно с \(moment(until, now: now, calendar: calendar))" : "")
    }

    /// «Доступ запрещён»: how long it lasts isn't known.
    static func banned(_ number: Int?) -> String {
        "Сайт закрыл доступ\(number.map { " (ошибка \($0))" } ?? ""). Проверенное сохранено. Продолжайте, когда сайт снова откроется у вас в браузере"
    }

    /// «0:09», and on another day «27 декабря, 0:09».
    static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        guard !calendar.isDate(date, inSameDayAs: now) else { return time }
        let months = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"]
        return "\(parts.day ?? 0) \(months[(parts.month ?? 1) - 1]), \(time)"
    }

    /// The notification's.
    static func ready(add: Int, behind: Int) -> String {
        list(add > 0 ? "Можно добавить: \(add.grouped)" : nil, behind > 0 ? "Сайт отстаёт: \(behind.grouped)" : nil, by: " · ") ?? "Нового для сайта нет"
    }

    /// `checked` of `total`: asked about; `chosen`: not sent yet; `changed`: chosen, but the site has something else by now.
    static func status(added: Int, sent: Int, checked: Int, total: Int, chosen: Int, changed: Int) -> String {
        list(
            checked > 0 && checked < total ? self.checked(checked, of: total) : nil, checked == 0 && total > 0 ? "С сайтом ещё не сверено" : nil,
            added > 0 ? "Добавлено: \(added.grouped)" : nil, sent > 0 ? "Отправлено на сайт: \(sent.grouped)" : nil, chosen > 0 ? "Ждёт отправки: \(chosen.grouped)" : nil,
            changed > 0 ? "Не отправлено, на сайте уже иначе: \(changed.grouped)" : nil, by: " · "
        ) ?? "Сверено с сайтом"
    }

    // MARK: «Что добавить из файла»

    static func about(_ section: ImportChoice.Section, hasSeries: Bool, hasFilms: Bool) -> String {
        switch section {
        case .add:
            "Этого нет в истории вашего аккаунта на сайте. Отмеченное появится в «Истории» и «Итогах», а на сайт уйдёт " + (list(
                hasSeries ? "у сериала последняя просмотренная серия" : nil, hasFilms ? "у фильма отметка «Просмотрен»" : nil, by: ", "
            ) ?? "") + "."
        case .behind: "В MyShows вы ушли дальше, чем на сайте. Отмеченное появится в «Истории» и «Итогах», а на сайте сдвинется вперёд."
        case .already: "Это на сайте уже есть, а в КиноЗале нет. Отмеченное появится только в «Истории» и «Итогах», на сайт ничего не уйдёт."
        case .dates: "День в файле не совпадает с тем, что в «Истории». Выберите верный: он будет в «Истории» и «Итогах», на сайт ничего не уйдёт. Пока не выбрано, действует день из КиноЗала, а если его нет, с сайта."
        case .settled: "Это есть и в КиноЗале, и на сайте, или вы решили оставить всё как есть."
        case .missing: "Этого на сайте не нашлось, поэтому добавить нельзя: открыть было бы нечего."
        case .skipped: "Это КиноЗал не добавит, причина указана у каждого."
        case .sent: "Это вы добавили в «Историю» и «Итоги» и отправили на сайт."
        }
    }

    /// «Выбрано: 12 сериалов и 3 фильма · на сайт уйдёт 10, примерно 8 мин».
    static func chosen(series: Int, films: Int, toSite: Int, minutes: Int) -> String {
        guard let titles = list(self.series(series), self.films(films), by: " и ") else { return "Ничего не выбрано" }
        return "Выбрано: \(titles)" + (toSite > 0 ? " · на сайт уйдёт \(toSite.grouped), примерно \(time(minutes))" : "")
    }

    /// «Добавит 95 серий из 100».
    static func adds(_ lacks: Int, of total: Int, isSeries: Bool) -> String {
        guard isSeries else { return "В КиноЗале ещё нет" }
        return lacks < total ? "Добавит \(lacks.counted("серию", "серии", "серий")) из \(total.grouped)" : "Добавит \(lacks.counted("серию", "серии", "серий"))"
    }

    /// «142 серии: 3 марта 2026 → 17 мая 2024».
    static func late(_ group: LateMarks.Group) -> String {
        let (first, last) = (ReleaseDay.full(group.first), ReleaseDay.full(group.last))
        return "\(group.count.counted("серия", "серии", "серий")): \(first == last ? first : "\(first) – \(last)") → \(ReleaseDay.full(group.end))"
    }

    static func lateTitle(_ asked: [LateTitle.Asked]) -> String {
        "Поправить даты у \(Set(asked.map(\.title.id)).count.counted("сериала", "сериалов", "сериалов"))?"
    }

    /// For all that's shown.
    static func pickAll(_ count: Int, fromFile: Bool) -> String {
        "\(count.counted("запись получит", "записи получат", "записей получат")) \(fromFile ? "день из файла" : "день, который в «Истории» сейчас"). Решение можно изменить у каждой. На сайте ничего не изменится."
    }

    /// What «Добавить выбранные» does.
    static func effect(toSite: Int) -> String {
        "Записи сразу появятся в «Истории» и «Итогах» с датами из файла. " + (toSite > 0
            ? "Изменится и история вашего аккаунта на сайте: дата там будет сегодняшняя, отменить всё разом нельзя." : "На сайте ничего не изменится.")
    }

    static func time(_ minutes: Int) -> String { minutes < 60 ? "\(minutes) мин" : "\(Int((Double(minutes) / 60).rounded())) ч" }

    /// «Удалить импортированное?»
    static func removal(sent: Int) -> String {
        "Из «Истории» и «Итогов» пропадёт всё, что пришло из файла. Просмотры в КиноЗале\(sent > 0 ? " и отметки, уже отправленные на сайт," : "") останутся."
    }

    static func series(_ count: Int) -> String? { count > 0 ? count.counted("сериал", "сериала", "сериалов") : nil }
    static func films(_ count: Int) -> String? { count > 0 ? count.counted("фильм", "фильма", "фильмов") : nil }

    static func list(_ parts: String?..., by separator: String) -> String? {
        let parts = parts.compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: separator)
    }
}
