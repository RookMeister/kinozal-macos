import ComposableArchitecture
import Defaults
import SwiftUI

/// Everything under a title's banner, once the page is in. Equal while the page's data is: the banner's own changes
/// (its buttons, the trailer) don't draw all this again; what it reads from the store it follows itself.
struct DetailsSections: View {
    let details: MovieDetailed
    let store: StoreOf<DetailsFeature>
    /// Starts the episode (nil: whatever is chosen).
    let play: (MovieEpisode?) -> Void

    @Environment(\.kpMetrics) private var metrics
    @Default(.isLoggedIn) private var isLoggedIn

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.sectionGap) {
            about

            // Only with something to choose: an empty slot would still take the sections' spacing.
            if let selection = store.scope(state: \.selection, action: \.selection),
               details.series != nil || (details.voiceActing?.count ?? 0) > 1
            {
                WatchOptionsView(store: selection, pageActings: details.voiceActing ?? [], pageIsSeries: details.series != nil, popularity: details.voiceActingRating ?? []) { episode in
                    play(episode)
                }
            }

            if let directors = details.producer, !directors.isEmpty {
                people(directors.count > 1 ? "Режиссёры" : "Режиссёр", directors)
            }

            if let actors = details.actors, !actors.isEmpty {
                people("В ролях", actors)
            }

            if let franchise = details.franchise, !franchise.isEmpty {
                FranchiseSection(parts: franchise, currentId: details.movieId.id)
            }

            if let schedule = details.schedule, !schedule.isEmpty {
                ScheduleSection(schedule: schedule, selection: store.scope(state: \.selection, action: \.selection))
            }

            if !details.watchAlsoMovies.isEmpty {
                KPRow(title: "Смотрите также", items: details.watchAlsoMovies, eager: true) { movie in
                    CardView(movie: movie).equatable()
                }
            }

            if let comments = store.scope(state: \.comments, action: \.comments) {
                CommentsSection(store: comments)
            }
        }
    }

    private func people(_ title: String, _ people: [PersonSimple]) -> some View {
        KPRow(title: title, items: people, itemWidth: metrics.personColumn, spacing: metrics.compact ? 14 : 16, eager: true) { person in
            PersonCircle(person: person)
        }
    }

    // MARK: - Facts

    /// «О сериале», right under the banner: what it's about, then the facts.
    private var about: some View {
        VStack(alignment: .leading, spacing: metrics.stackGap + 4) {
            KPSectionTitle(title: details.series != nil ? "О сериале" : "О фильме")

            if !details.description.isEmpty {
                Text(verbatim: details.description)
                    .font(KP.font(metrics.body))
                    .lineSpacing(4)
                    .foregroundStyle(KP.fg80)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 900, alignment: .leading)
                    .padding(.bottom, 4)
            }

            HStack(alignment: .top, spacing: metrics.compact ? 32 : 40) {
                VStack(alignment: .leading, spacing: metrics.compact ? 10 : 12) {
                    if let slogan = details.slogan, !slogan.isEmpty, slogan != "-" {
                        FactRow(label: "Слоган") {
                            Text(verbatim: slogan).italic()
                        }
                    }
                    if let releaseDate = details.releaseDate, !releaseDate.isEmpty {
                        FactRow(label: "Дата выхода") { Text(verbatim: releaseDate) }
                    }
                    if let countries = details.countries, !countries.isEmpty {
                        FactRow(label: "Страна") { ChipLinks(items: countries) }
                    }
                    if let genres = details.genres, !genres.isEmpty {
                        FactRow(label: "Жанр") { ChipLinks(items: genres) }
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)

                VStack(alignment: .leading, spacing: metrics.compact ? 10 : 12) {
                    if let rating = details.rating {
                        FactRow(label: "Рейтинг сайта") {
                            SiteRating(rating: rating, rated: details.rated, votes: details.votes, canRate: isLoggedIn) { value in
                                store.send(.rate(value))
                            }
                        }
                    }
                    if details.imdbRating != nil || details.kpRating != nil || details.waRating != nil {
                        FactRow(label: "Оценки") {
                            HStack(spacing: 8) {
                                if let r = details.imdbRating { RatingLink(source: "IMDb", rating: r) }
                                if let r = details.kpRating { RatingLink(source: "КиноПоиск", rating: r) }
                                if let r = details.waRating { RatingLink(source: "World Art", rating: r) }
                            }
                        }
                    }
                    if let lists = details.lists, !lists.isEmpty {
                        FactRow(label: "В списках") { ChipLinks(items: lists) }
                    }
                    if let collections = details.collections, !collections.isEmpty {
                        FactRow(label: "Подборки") { ChipLinks(items: collections) }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
            }
        }
        .padding(.horizontal, KP.gutter)
    }
}

extension DetailsSections: Equatable {
    nonisolated static func == (lhs: DetailsSections, rhs: DetailsSections) -> Bool {
        lhs.details == rhs.details
    }
}
