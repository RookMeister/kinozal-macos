import SwiftUI

/// A title in «Досмотреть». A click opens the title's page (КиноЗал: never straight into the player; «Продолжить
/// просмотр» in its menu does that). Where you
/// are sits on the poster («1 сезон 7 серия · Дубляж»), what's left at its corner («Ещё 12 серий»), the years and the
/// day you watched under it («2017–2021 · 12.10.2026»). When this Mac played that very episode or film, a bar shows
/// how far, and the line under it says what's left («Осталось 42 мин · 12.10.2026»).
struct WatchingLaterCardView: View {
    private let movie: MovieWatchLater
    private let fixedWidth: CGFloat?

    @Environment(\.kpMetrics) private var metrics
    @Environment(\.kpWatchHistory) private var history

    /// width: nil is the size tier's card width.
    init(movie: MovieWatchLater, width: CGFloat? = nil) {
        self.movie = movie
        fixedWidth = width
    }

    private var simple: MovieSimple { movie.simple }

    /// «1 сезон 7 серия (Дубляж)» → «1 сезон 7 серия · Дубляж»; a watched one says so.
    private var note: String? {
        if movie.watched { return "Просмотрено" }
        let info = movie.watchingInfo.trim()
        guard !info.isEmpty else { return nil }
        // The demo keeps only a series' place («1 сезон 7 серия»), never a voice-over.
        if KPDemo.isOn {
            let place = info.substringBefore("(").trim()
            return place.contains("сери") ? place : nil
        }
        guard info.contains("(") else { return info }
        let voice = info.substringAfter("(").substringBeforeLast(")").trim()
        let place = info.substringBefore("(").trim()
        return [place, voice].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// This Mac's progress, only if it's for where the site says you are: watched on, say, the TV since, a bar for an
    /// earlier episode would be wrong.
    private var progress: WatchHistory? {
        guard !movie.watched, let entry = history[movie.watchLaterId.id], entry.fraction != nil else { return nil }
        guard let place = movie.place else { return entry }
        // By number: the site writes «1 сезон», its ids may read «01».
        func same(_ a: String, _ b: String) -> Bool { Int(a).map { $0 == Int(b) } ?? (a == b) }
        return same(entry.season, place.season) && same(entry.episode, place.episode) ? entry : nil
    }

    /// «Осталось 42 мин · 12.10.2026», or «2017–2021 · 12.10.2026».
    private var subtitle: String? {
        let parts = [progress?.remainingText ?? movie.years, movie.date.replacingOccurrences(of: "-", with: ".").trim().firstLetterUppercased]
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        KPRouteLink(route: .details(simple)) {
            KPPosterCard(
                title: movie.name,
                subtitle: subtitle,
                kind: movie.watched ? nil : movie.episodesLeft,
                note: note,
                progress: progress?.fraction,
                width: fixedWidth ?? metrics.card
            ) {
                // Decoded at the card's fixed pixel size whatever the tier, so the title's page finds it in memory.
                KPRemoteImage(url: movie.cover, downsample: KP.cardPosterPixels())
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: "Открывает страницу"))
        .opacity(movie.watched ? 0.55 : 1)
        .disabled(movie.watchLaterId.id == nil)
    }
}

extension WatchingLaterCardView: Equatable {
    nonisolated static func == (lhs: WatchingLaterCardView, rhs: WatchingLaterCardView) -> Bool {
        lhs.movie == rhs.movie
    }
}

extension MovieWatchLater {
    /// A fresh copy of the list with the ids the titles had in `old`: each fetch makes new ones, which would redraw
    /// every card and lose a row's scroll position although nothing changed.
    static func keepingIds(_ movies: [MovieWatchLater], from old: [MovieWatchLater]) -> [MovieWatchLater] {
        guard !old.isEmpty else { return movies }
        let ids = Dictionary(old.map { ($0.watchLaterId, $0.id) }, uniquingKeysWith: { first, _ in first })
        var used: Set<UUID> = []
        return movies.map { movie in
            guard let id = ids[movie.watchLaterId], used.insert(id).inserted else { return movie }
            return MovieWatchLater(
                watchLaterId: movie.watchLaterId, name: movie.name, cover: movie.cover, details: movie.details,
                watchingInfo: movie.watchingInfo, date: movie.date, buttonText: movie.buttonText, dataId: movie.dataId,
                watched: movie.watched, id: id
            )
        }
    }

    /// The title as a link target (its page, or straight into the player).
    var simple: MovieSimple {
        MovieSimple(movieId: watchLaterId, name: name, poster: cover)
    }

    /// The season and episode in «1 сезон 7 серия (Дубляж)»: the site's numbers, as the player saves them. nil for a film.
    var place: (season: String, episode: String)? {
        guard let match = watchingInfo.range(of: "(\\d+)\\s*сезон\\s*(\\d+)\\s*серия", options: .regularExpression) else { return nil }
        let numbers = watchingInfo[match].split(whereSeparator: { !$0.isNumber }).map(String.init)
        return numbers.count >= 2 ? (numbers[0], numbers[1]) : nil
    }

    /// «смотреть ещё 12 серий в 2 сезоне» → «Ещё 12 серий»; «смотреть следующий 4 сезон», «доступен 2 сезон от …» →
    /// «След. 4 сезон».
    var episodesLeft: String? {
        guard let text = buttonText else { return nil }
        if let match = text.range(of: "(следующий|доступен)\\s+\\d+\\s+сезон", options: [.regularExpression, .caseInsensitive]),
           let number = text[match].range(of: "\\d+", options: .regularExpression)
        {
            return "След. \(text[match][number]) сезон"
        }
        guard let match = text.range(of: "ещ[её]\\s+\\d+\\s+\\S+", options: [.regularExpression, .caseInsensitive])
        else { return nil }
        let words = text[match].split(whereSeparator: \.isWhitespace).dropFirst()
        return (["Ещё"] + words.map(String.init)).joined(separator: " ")
    }

    /// «(2017-2021, проект завершен)» → «2017–2021», «(2011 - ...)» → «2011–…».
    var years: String {
        details
            .replacingOccurrences(of: "[()]", with: "", options: .regularExpression)
            .replacingOccurrences(of: ",\\s*проект завершен", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\s*-\\s*\\.\\.\\.", with: "–…", options: .regularExpression)
            .replacingOccurrences(of: "\\s*-\\s*", with: "–", options: .regularExpression)
            .trim()
    }

    /// A series: it has a season in «where you are», or its years are still open («2011–…»).
    var isSeries: Bool {
        watchingInfo.contains("сезон") || details.contains("...") || details.contains("–…")
    }

    /// «1 сезон 7 серия (Дубляж)» → season 1, episode 7.
    var watchingEpisode: (season: Int, episode: Int)? {
        guard let match = watchingInfo.range(of: "\\d+\\s*сезон\\s*\\d+\\s*серия", options: .regularExpression) else { return nil }
        let numbers = watchingInfo[match].split { !$0.isNumber }.compactMap { Int($0) }
        guard numbers.count == 2 else { return nil }
        return (numbers[0], numbers[1])
    }
}

extension View {
    /// The continue list's right-click menu: go on watching, open the page, move it to another list, mark it watched
    /// (or not), take it off the list.
    func kpWatchingMenu(
        _ movie: MovieWatchLater,
        segment: WatchingSegment? = nil,
        isMovedByHand: Bool = false,
        moveTo: ((WatchingSegment?) -> Void)? = nil,
        switchWatched: @escaping () -> Void,
        remove: @escaping () -> Void
    ) -> some View {
        modifier(WatchingMenu(movie: movie, segment: segment, isMovedByHand: isMovedByHand, moveTo: moveTo, switchWatched: switchWatched, remove: remove))
    }
}

private struct WatchingMenu: ViewModifier {
    let movie: MovieWatchLater
    let segment: WatchingSegment?
    let isMovedByHand: Bool
    let moveTo: ((WatchingSegment?) -> Void)?
    let switchWatched: () -> Void
    let remove: () -> Void

    @Environment(\.kpNavigate) private var navigate

    func body(content: Content) -> some View {
        content.contextMenu {
            if !movie.watched {
                Button {
                    navigate(.watch(movie.simple))
                } label: {
                    Label { Text(verbatim: "Продолжить просмотр") } icon: { Image(systemName: "play.fill") }
                }
            }
            Button {
                navigate(.details(movie.simple))
            } label: {
                Label { Text(verbatim: "Подробнее") } icon: { Image(systemName: "info.circle") }
            }
            Divider()
            // «Просмотрен» is the site's mark, below; the other lists are this Mac's.
            if let moveTo, !movie.watched {
                Menu {
                    ForEach(WatchingSegment.allCases.filter { $0 != .watched }) { target in
                        Button {
                            moveTo(target)
                        } label: {
                            Label { Text(verbatim: target.title) } icon: { Image(systemName: target.symbol) }
                        }
                        .disabled(target == segment)
                    }
                    if isMovedByHand {
                        Divider()
                        Button {
                            moveTo(nil)
                        } label: {
                            Label { Text(verbatim: "Определять автоматически") } icon: { Image(systemName: "wand.and.stars") }
                        }
                    }
                } label: {
                    Label { Text(verbatim: "Перенести в…") } icon: { Image(systemName: "arrow.right.circle") }
                }
            }
            Button {
                switchWatched()
            } label: {
                Label {
                    Text(verbatim: movie.watched ? "Отметить как непросмотренное" : "Отметить как просмотренное")
                } icon: {
                    Image(systemName: movie.watched ? "eye.slash" : "checkmark.circle")
                }
            }
            Button(role: .destructive) {
                remove()
            } label: {
                Label { Text(verbatim: "Убрать из списка") } icon: { Image(systemName: "trash") }
            }
        }
    }
}
