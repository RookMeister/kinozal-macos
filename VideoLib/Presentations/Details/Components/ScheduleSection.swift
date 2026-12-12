import ComposableArchitecture
import SwiftUI

/// «Выход серий»: one season at a time, the newest episode first: its name, date, whether it's out and whether
/// it's watched (a click on that marks it, where the chosen voice-over has the episode).
struct ScheduleSection: View {
    /// Read from the site's schedule once, not with every tick.
    private let seasons: [Season]
    /// Where the seasons, the episodes out and the ticks come from; nil when there's nothing to play yet.
    private let selection: StoreOf<MovieSelectionFeature>?

    @Environment(\.kpMetrics) private var metrics
    @State private var chosen: Int?
    @State private var isExpanded = false

    /// Rows before «Показать все»: a season of a long-running anime has hundreds.
    private static let shortCount = 12
    /// Up to this many (more only after «Показать все») are laid out with the page: a lazy list makes its rows mid-scroll, and the whole page is
    /// measured again as its height settles.
    private static let eagerCount = 200

    private struct Row: Identifiable {
        let item: SeriesScheduleItem
        let place: EpisodePlace
        let day: Date?
        var id: UUID { item.id }
    }

    private struct Season: Identifiable {
        let number: Int
        let rows: [Row]
        var id: Int { number }
    }

    init(schedule: [SeriesScheduleGroup], selection: StoreOf<MovieSelectionFeature>?) {
        self.selection = selection
        let rows = schedule.flatMap(\.items).compactMap { item in
            EpisodePlace(item.title).map { Row(item: item, place: $0, day: ReleaseDay.parse(item.releaseDate)) }
        }
        seasons = Dictionary(grouping: rows, by: \.place.season)
            .map { Season(number: $0.key, rows: $0.value.sorted { $0.place > $1.place }) }
            .sorted { $0.number > $1.number }
    }

    var body: some View {
        // The season you're in, until another is picked; the latest one when the schedule doesn't have it.
        let wanted = chosen ?? selection?.selectedSeason.flatMap { Int($0.seasonId) }
        if let season = seasons.first(where: { $0.number == wanted }) ?? seasons.first {
            VStack(alignment: .leading, spacing: metrics.stackGap) {
                HStack(spacing: 14) {
                    KPSectionTitle(title: "Выход серий")
                    if seasons.count > 1 {
                        KPSelect(title: "\(season.number) сезон") {
                            Picker("Сезон", selection: Binding(get: { season.number }, set: { chosen = $0; isExpanded = false })) {
                                ForEach(seasons) { Text(verbatim: "\($0.number) сезон").tag($0.number) }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                        }
                    }
                    Spacer()
                    if season.rows.count > Self.shortCount {
                        KPLinkButton(title: isExpanded ? "Свернуть" : "Показать все \(season.rows.count)") {
                            withAnimation(.snappy) { isExpanded.toggle() }
                        }
                    }
                }

                let rows = isExpanded ? season.rows[...] : season.rows.prefix(Self.shortCount)
                if rows.count <= Self.eagerCount {
                    VStack(spacing: 4) { ForEach(rows) { line($0) } }
                } else {
                    LazyVStack(spacing: 4) { ForEach(rows) { line($0) } }
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(.horizontal, KP.gutter)
        }
    }

    private func line(_ row: Row) -> some View {
        let playable = episode(row.place)
        return ScheduleLine(
            item: row.item,
            // Today's is out only once it's on the site.
            isOut: playable != nil || row.day.map { $0 < Calendar.current.startOfDay(for: .now) } ?? false,
            isWatched: playable.map { selection?.state.isWatched($0.season, $0.episode) == true } ?? false,
            canMark: playable != nil
        ) { watched in
            if let playable { selection?.send(.setWatched(watched, playable.season, playable.episode)) }
        }
        .equatable()
    }

    /// The episode in the chosen voice-over, if it has it.
    private func episode(_ place: EpisodePlace) -> (season: MovieSeason, episode: MovieEpisode)? {
        guard let season = selection?.seasons?.first(where: { Int($0.seasonId) == place.season }),
              let episode = season.episodes.first(where: { Int($0.episodeId) == place.episode })
        else { return nil }
        return (season, episode)
    }
}

/// An episode of the schedule: drawn again only when what it says changes.
private struct ScheduleLine: View {
    let item: SeriesScheduleItem
    let isOut: Bool
    let isWatched: Bool
    let canMark: Bool
    let mark: (Bool) -> Void

    var body: some View {
        HStack(spacing: 14) {
            facts
                // Nothing to press here: not looked through for the pointer, nor for the window's drag area, as it scrolls.
                .allowsHitTesting(false)

            // An episode that isn't out has no button.
            if canMark {
                Button { mark(!isWatched) } label: { tick }
                    .buttonStyle(.plain)
                    .help(isWatched ? "Снять отметку «Просмотрено»" : "Отметить просмотренной")
            } else {
                tick.allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface.opacity(0.7))
                .allowsHitTesting(false)
        }
    }

    private var facts: some View {
        HStack(spacing: 14) {
            Text(verbatim: item.title)
                .font(KP.font(13, .semibold))
                .foregroundStyle(KP.fg55)
                .frame(width: 136, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.russianEpisodeName)
                    .font(KP.font(14, .medium))
                    .foregroundStyle(KP.fg)
                if let original = item.originalEpisodeName {
                    Text(verbatim: original)
                        .font(KP.font(12))
                        .foregroundStyle(KP.fg38)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: item.releaseDate)
                .font(KP.font(13, .medium))
                .foregroundStyle(KP.fg70)
                .lineLimit(1)
                .fixedSize()

            Label(isOut ? "Вышла" : "Ожидается", systemImage: isOut ? "checkmark.circle.fill" : "clock")
                .font(KP.font(13, .semibold))
                .foregroundStyle(isOut ? KP.good : KP.sun)
                .frame(width: 104, alignment: .leading)
        }
    }

    private var tick: some View {
        HStack(spacing: 7) {
            Image(systemName: isWatched ? "eye" : "eye.slash").frame(width: 20)
            Text(verbatim: isWatched ? "Просмотрено" : "Не просмотрено")
        }
        .font(KP.font(13, .medium))
        .foregroundStyle(isWatched ? KP.fg : KP.fg55)
        .frame(width: 136, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension ScheduleLine: Equatable {
    nonisolated static func == (lhs: ScheduleLine, rhs: ScheduleLine) -> Bool {
        lhs.item == rhs.item && lhs.isOut == rhs.isOut && lhs.isWatched == rhs.isWatched && lhs.canMark == rhs.canMark
    }
}
