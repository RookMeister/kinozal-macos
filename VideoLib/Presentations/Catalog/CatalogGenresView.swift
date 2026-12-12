import SwiftUI

/// Over a section's titles in «Каталог»: its genres as capsules, and «Лучшие» for a genre and a year.
struct CatalogGenresView: View {
    private let type: MovieType

    init(type: MovieType) {
        self.type = type
        _bestGenre = State(initialValue: type.best.genres.first)
        _bestYear = State(initialValue: type.best.years.first)
    }

    @State private var bestGenre: MovieGenre?
    @State private var bestYear: MovieYear?
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.stackGap + 4) {
            FlowLayout(spacing: 8) {
                ForEach(type.genres) { genre in
                    GenreChip(genre: genre)
                }
            }

            if let best = bestGenre, let bestYear {
                // Wraps onto a second line in a narrow window instead of pushing the page wider than it is.
                FlowLayout(spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "trophy.fill")
                            .foregroundStyle(KP.sun)
                        Text(verbatim: type.best.name)
                            .font(KP.font(14, .semibold))
                            .foregroundStyle(KP.fg80)
                    }
                    .frame(height: 30)

                    Picker(selection: $bestGenre) {
                        ForEach(type.best.genres) { genre in
                            Text(genre.name).tag(MovieGenre?.some(genre))
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()

                    Picker(selection: $bestYear) {
                        ForEach(type.best.years) { year in
                            Text(year.name).tag(MovieYear?.some(year))
                        }
                    } label: {
                        EmptyView()
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()

                    KPRouteLink(route: .list(.init(name: type.name, listId: best.genreId + (bestYear.year != 0 ? "\(bestYear.year)/" : "")))) {
                        Text(verbatim: "Показать")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
            }
        }
        .padding(.horizontal, KP.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A genre as a pill (KPPill's size), white under the pointer.
private struct GenreChip: View {
    let genre: MovieGenre
    @State private var hover = false
    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        KPRouteLink(route: .genre(genre)) {
            Text(verbatim: genre.name)
                .font(KP.font(metrics.pillFont, .medium))
                .foregroundStyle(hover ? KP.ink : KP.fg80)
                .padding(.horizontal, metrics.pillPaddingH)
                .padding(.vertical, metrics.pillPaddingV)
                .background(Capsule().fill(hover ? KP.fg : KP.chip))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
        .animation(.snappy(duration: 0.15), value: hover)
    }
}

extension CatalogGenresView: Equatable {
    nonisolated static func == (lhs: CatalogGenresView, rhs: CatalogGenresView) -> Bool {
        lhs.type.id == rhs.type.id
    }
}
