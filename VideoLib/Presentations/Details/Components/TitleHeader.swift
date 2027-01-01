import SwiftUI

/// The top of a title's page: the poster at the left; the name, what to do, what it's about and the facts beside it.
/// Once the name has gone up under the window's bar, the bar shows it (see kpBarTitle).
/// Until the page is in (details nil) grey stand-ins keep the places of what's still coming.
struct TitleHeader<Actions: View>: View {
    let kicker: String?
    let details: MovieDetailed?
    let previewTitle: String
    let previewPoster: String?
    let canRate: Bool
    let rate: (Int) -> Void
    @ViewBuilder var actions: () -> Actions

    /// The name is out of sight, above the window's bar's lower edge.
    @State private var isNameAway = false
    @Environment(\.kpMetrics) private var metrics
    @Environment(\.kpPageWidth) private var pageWidth
    @Environment(\.kpBarTitle) private var barTitle

    private var title: String { details?.nameRussian ?? previewTitle }

    var body: some View {
        HStack(alignment: .top, spacing: metrics.compact ? 36 : 44) {
            poster

            VStack(alignment: .leading, spacing: metrics.compact ? 18 : 22) {
                name

                actions()
                    // The buttons' hints lie over the description.
                    .zIndex(1)

                if let details {
                    if !details.description.isEmpty {
                        Text(verbatim: details.description)
                            .font(KP.font(metrics.body))
                            .lineSpacing(4)
                            .foregroundStyle(KP.fg80)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 900, alignment: .leading)
                    }
                    TitleFacts(details: details, canRate: canRate, rate: rate)
                } else {
                    textPlaceholder
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, KP.gutter)
        .kpBelowTopBar()
        .onChange(of: isNameAway ? title : nil) { _, name in
            withAnimation(.easeInOut(duration: 0.2)) { barTitle.wrappedValue = name }
        }
    }

    // MARK: - Poster

    private var poster: some View {
        let width = LayoutMath.titlePoster(page: pageWidth, most: metrics.titlePoster)
        // The card's picture (decoded at the card's size, so straight from memory, in the first frame) stays
        // underneath; the large one fades in over it, so the picture only sharpens, never dims.
        return ZStack {
            KP.surface
            if let poster = previewPoster ?? details?.poster {
                KPRemoteImage(url: poster, downsample: previewPoster == nil ? nil : KP.cardPosterPixels(), immediate: true)
                    .frame(width: width, height: width * 1.5)
            }
            // The large poster, or the page's own one when there's none (left out when it is the very picture already
            // underneath).
            if let details {
                let large = details.hposter.isEmpty ? details.poster : details.hposter
                if !large.isEmpty, previewPoster != nil || large != details.poster {
                    KPRemoteImage(url: large, downsample: CGSize(width: metrics.titlePoster * 2, height: metrics.titlePoster * 3), clearPlaceholder: true)
                        .frame(width: width, height: width * 1.5)
                        .transition(.identity)
                }
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    // MARK: - Name

    private var name: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let kicker {
                Text(verbatim: kicker.uppercased())
                    .font(KP.font(metrics.kicker, .bold))
                    .tracking(1.6)
                    .foregroundStyle(KP.sun)
            }
            Text(verbatim: title)
                // By the card's name while there is one: the size doesn't jump when the full name comes in.
                .font(KP.font((previewTitle.isEmpty ? title : previewTitle).count > 28 ? metrics.displayLong : metrics.display, .heavy))
                .tracking(metrics.compact ? -0.6 : -0.8)
                .foregroundStyle(KP.fg)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY < KP.topBarHeight } action: { isNameAway = $0 }
            if let original = details?.nameOriginal, !original.isEmpty {
                Text(verbatim: original)
                    .font(KP.font(metrics.original, .medium))
                    .foregroundStyle(KP.fg55)
                    .lineLimit(2)
            } else if details == nil {
                KPSkeleton(width: 170, height: 14)
                    .padding(.vertical, 3.5)
            }
        }
    }

    /// The description's and the facts' places while the page loads.
    private var textPlaceholder: some View {
        VStack(alignment: .leading, spacing: metrics.compact ? 10 : 12) {
            ForEach([620, 590, 610, 380] as [CGFloat], id: \.self) { width in
                KPSkeleton(height: 13).frame(maxWidth: width)
            }
            Color.clear.frame(height: 4)
            ForEach([260, 220, 140, 180, 300] as [CGFloat], id: \.self) { width in
                KPSkeleton(height: 16).frame(maxWidth: width)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The facts beside the poster: the ratings (the site's own takes yours), who, when, where, how long, and the links to
/// its genres, lists and collections.
private struct TitleFacts: View {
    let details: MovieDetailed
    let canRate: Bool
    let rate: (Int) -> Void

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.compact ? 9 : 11) {
            ratings
            facts
            links
        }
    }

    @ViewBuilder
    private var ratings: some View {
        if let rating = details.rating {
            FactRow(label: "Рейтинг сайта") {
                SiteRating(rating: rating, rated: details.rated, votes: details.votes, canRate: canRate, rate: rate)
            }
        }
        if details.imdbRating != nil || details.kpRating != nil || details.waRating != nil {
            FactRow(label: "Оценки") {
                FlowLayout(spacing: 8) {
                    if let r = details.imdbRating { RatingLink(source: "IMDb", rating: r) }
                    if let r = details.kpRating { RatingLink(source: "КиноПоиск", rating: r) }
                    if let r = details.waRating { RatingLink(source: "World Art", rating: r) }
                }
            }
        }
    }

    @ViewBuilder
    private var facts: some View {
        if let directors = details.producer, !directors.isEmpty {
            FactRow(label: directors.count > 1 ? "Режиссёры" : "Режиссёр") { ChipLinks(items: directors) }
        }
        if let releaseDate = details.releaseDate, !releaseDate.isEmpty {
            FactRow(label: "Дата выхода") { Text(verbatim: releaseDate) }
        } else if let year = details.displayYear {
            FactRow(label: "Год") { Text(verbatim: year) }
        }
        if let duration = details.duration, duration > 0 {
            FactRow(label: "Длительность") {
                Text(verbatim: duration >= 60 ? "\(duration / 60) ч \(duration % 60) мин" : "\(duration) мин")
            }
        }
        if let slogan = details.slogan, !slogan.isEmpty, slogan != "-" {
            FactRow(label: "Слоган") { Text(verbatim: slogan).italic() }
        }
    }

    @ViewBuilder
    private var links: some View {
        if let countries = details.countries, !countries.isEmpty {
            FactRow(label: "Страна") { ChipLinks(items: countries) }
        }
        if let genres = details.genres, !genres.isEmpty {
            FactRow(label: "Жанр") { ChipLinks(items: genres) }
        }
        if let lists = details.lists, !lists.isEmpty {
            FactRow(label: "В списках") { ChipLinks(items: lists) }
        }
        if let collections = details.collections, !collections.isEmpty {
            FactRow(label: "Подборки") { ChipLinks(items: collections) }
        }
    }
}
