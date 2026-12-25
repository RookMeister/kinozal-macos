import Foundation

/// What went to the site from the import, and how that ended. Free of the app, so `scripts/tests` can check it.
struct SentImport: Codable, Equatable, Sendable {
    enum Outcome: Int, Codable, CaseIterable, Sendable {
        /// Kept on disk until the site takes it.
        case waiting
        case refused
        case sent

        var title: String {
            switch self {
            case .waiting: "Ждёт отправки на сайт"
            case .refused: "На сайт не отправлено"
            case .sent: "Отправлено на сайт"
            }
        }
    }

    let titleId: String
    /// When the site took it, or when it was begun.
    var at: Double
    /// Empty for a film.
    var season = ""
    var episode = ""
    var outcome = Outcome.waiting
    var reason: String?

    /// `record`: nil for what an earlier build sent, then the time isn't known. `isQueued`: still among the marks that go
    /// by themselves later; `isTickQueued`: only the film's «Просмотрен» is.
    static func outcome(_ state: ImportSyncRule.State, record: SentImport?, isQueued: Bool, isTickQueued: Bool, isAdded: Bool) -> (outcome: Outcome, reason: String?)? {
        switch state {
        case .refused: return (.refused, record?.reason ?? state.reason)
        case .sent:
            if isQueued { return (.waiting, "уйдёт на сайт само") }
            if record?.outcome == .refused { return (.refused, record?.reason ?? ImportSyncRule.State.refused.reason) }
            // Neither taken nor waiting any longer.
            if record?.outcome == .waiting { return (.refused, "отметка снята до отправки") }
            return isTickQueued ? (.waiting, "на сайте, ждёт отметки «Просмотрен»") : (.sent, nil)
        case .agreed, .chosen: return isAdded ? (.waiting, "ещё не отправлено") : nil
        case .missing, .unsure, .namesake, .noEpisode, .premium, .unread, .listless: return isAdded ? (.refused, state.reason) : nil
        case .waiting, .add, .behind, .left, .declined: return nil
        }
    }

    /// Whether an imported viewing is in «История» and «Итоги»: a file by itself adds nothing there, only what was chosen
    /// is added. `until`: the last day of the title when it was; what a later file brings has to be chosen anew. What an
    /// earlier build sent to the site was chosen too.
    static func isAdded(day: String, until: String?, state: ImportSyncRule.State?) -> Bool { until.map { day <= $0 } ?? (state == .sent) }

    /// «1 сезон, 5 серия · 25 декабря, 23:40».
    static func detail(place: String?, outcome: Outcome, reason: String?, day: String?, time: String?) -> String {
        [place ?? "Просмотрен", outcome == .sent ? [day, time].compactMap { $0 }.joined(separator: ", ") : reason ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
