import Foundation

/// What a version brought, for the window shown once after the update (WhatsNewView) and from Help → «Что нового».
struct WhatsNew: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let symbol: String
        let title: String
        let text: String
    }

    let version: String
    /// The version's main change, in a few words, and a line about it.
    let title: String
    let summary: String
    /// The picture: an SF Symbol and up to four words around it.
    let symbol: String
    let tags: [String]
    let points: [Point]
    let fixes: [String]

    /// Rewritten for a version with something to show. A version with small fixes alone leaves it as it is: nothing pops
    /// up after that update.
    static let latest = WhatsNew(
        version: "1.8.0",
        title: "Сразу с места остановки",
        summary: "Фильм или серия загружается сразу оттуда, где вы остановились.",
        symbol: "play.rectangle.fill",
        tags: ["Плеер", "Субтитры", "Главная", "Серии"],
        points: [
            Point(symbol: "house.fill", title: "Главная без ожидания", text: "При запуске видна прошлая главная, пока сайт отвечает."),
            Point(symbol: "play.circle.fill", title: "Начатые серии заметны", text: "Серия, которую вы не досмотрели, отмечена значком ▶."),
        ],
        fixes: [
            "Выбранные субтитры не сбрасываются при следующем запуске видео.",
            "Шкала плеера при загрузке показывает место остановки, а не 00:00.",
            "Сайт отмечает серию просмотренной через 30 секунд, а не сразу при открытии.",
        ]
    )

    /// Whether it's shown by itself: once, and not before the app has reached its version (`seen`: the last one shown).
    func isDue(seen: String?, appVersion: String) -> Bool {
        seen != version && appVersion.compare(version, options: .numeric) != .orderedAscending
    }
}
