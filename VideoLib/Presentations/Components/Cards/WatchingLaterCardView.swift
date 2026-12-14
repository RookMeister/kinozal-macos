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
        return EpisodePlace(season: entry.season, episode: entry.episode) == place ? entry : nil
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
                width: fixedWidth ?? metrics.card,
                movieId: movie.watchLaterId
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
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            // As on the site: a cross on the poster under the pointer takes it off the list (the menu has it too).
            .overlay(alignment: .topLeading) {
                if isHovered {
                    Button(action: remove) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(.black.opacity(0.6), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(7)
                    .help("Убрать из списка")
                    .accessibilityLabel(Text(verbatim: "Убрать из списка"))
                    .transition(.opacity)
                }
            }
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
            }
            .contextMenu {
            if !movie.watched {
                Button {
                    navigate(.watch(movie.simple))
                } label: {
                    Label { Text(verbatim: movie.isFromBookmarks ? "Смотреть" : "Продолжить просмотр") } icon: { Image(systemName: "play.fill") }
                }
            }
            Button {
                navigate(.details(movie.simple))
            } label: {
                Label { Text(verbatim: "Подробнее") } icon: { Image(systemName: "info.circle") }
            }
            Divider()
            // «Просмотрен» is the site's mark, below; the other lists are this Mac's.
            if let moveTo, !movie.watched, !movie.isFromBookmarks {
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
            // The tick is the continue list's: a title only bookmarked has none.
            if !movie.isFromBookmarks {
                Button {
                    switchWatched()
                } label: {
                    Label {
                        Text(verbatim: movie.watched ? "Отметить как непросмотренное" : "Отметить как просмотренное")
                    } icon: {
                        Image(systemName: movie.watched ? "eye.slash" : "checkmark.circle")
                    }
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
