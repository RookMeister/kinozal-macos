import ComposableArchitecture
import SwiftUI

/// Everything under a title's poster and facts, once the page is in. Equal while the page's data is: the changes at the
/// top (its buttons) don't draw all this again; what it reads from the store it follows itself.
struct DetailsSections: View {
    let details: MovieDetailed
    let store: StoreOf<DetailsFeature>
    /// Starts the episode (nil: whatever is chosen).
    let play: (MovieEpisode?) -> Void

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.sectionGap) {
            // Only for a series: an empty slot would still take the sections' spacing.
            if let selection = store.scope(state: \.selection, action: \.selection),
               details.series != nil
            {
                WatchOptionsView(store: selection) { episode in
                    play(episode)
                }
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
}

extension DetailsSections: Equatable {
    nonisolated static func == (lhs: DetailsSections, rhs: DetailsSections) -> Bool {
        lhs.details == rhs.details
    }
}
