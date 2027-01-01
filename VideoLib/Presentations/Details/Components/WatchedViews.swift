import ComposableArchitecture
import Defaults
import SwiftUI

/// The page's watched button: a tick to press, or «Просмотрено 27 августа» once a film or a whole series is watched.
/// A view of its own: the marks and this Mac's history change while something plays, and the page's top isn't
/// drawn again for them.
struct WatchedButton: View {
    let store: StoreOf<MovieSelectionFeature>
    let isSeries: Bool
    /// A line of «Ещё», not a button of the row.
    var inMenu = false

    @Default(.titleMarks) private var titleMarks
    @Environment(\.kpWatchHistory) private var history

    var body: some View {
        let watched = store.state.isTitleWatched
        // A series in the site's list: ticked there as a whole (its episodes are marked from their own menu).
        let wholeSeries = isSeries && store.siteWatched != nil
        Group {
            if inMenu {
                Button(action: toggle) {
                    Label(shortHint(watched: watched, wholeSeries: wholeSeries), systemImage: watched ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .labelStyle(.titleAndIcon)
            } else if watched, !isSeries || wholeSeries {
                Button(action: toggle) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                        Text(verbatim: WatchedStatus.text(date))
                    }
                }
                .buttonStyle(KPSecondaryButtonStyle())
                .kpHint(shortHint(watched: watched, wholeSeries: wholeSeries))
            } else {
                Button(action: toggle) {
                    Image(systemName: watched ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .buttonStyle(KPIconButtonStyle())
                .kpHint(shortHint(watched: watched, wholeSeries: wholeSeries))
            }
        }
        .transition(.opacity)
        // VoiceOver reads what the button does, not the name of its icon.
        .accessibilityLabel(Text(verbatim: inMenu ? shortHint(watched: watched, wholeSeries: wholeSeries) : hint(watched: watched, wholeSeries: wholeSeries)))
    }

    private func hint(watched: Bool, wholeSeries: Bool) -> String {
        watched ? "Просмотрено: снять отметку" : !isSeries ? "Отметить фильм просмотренным" : wholeSeries ? "Отметить сериал просмотренным" : "Отметить серию просмотренной"
    }

    /// What's seen, in the menu and under the button: the page says what it is, only an episode needs naming.
    private func shortHint(watched: Bool, wholeSeries: Bool) -> String {
        watched || (isSeries && !wholeSeries) ? hint(watched: watched, wholeSeries: wholeSeries) : "Отметить просмотренным"
    }

    /// A switch: pressed again, it takes the mark back.
    private func toggle() {
        store.send(.setTitleWatched(!store.state.isTitleWatched))
    }

    private var date: Date? {
        guard let id = store.details?.movieId.id else { return nil }
        return WatchedStatus(mark: titleMarks[id], history: history[id]).date
    }
}

/// «Франшиза»: its parts, each with whether it's watched and when.
struct FranchiseSection: View {
    let parts: [MovieFranchisePart]
    /// This title's number: its own row has no address in some lists.
    let currentId: String?

    @Default(.titleMarks) private var titleMarks
    @Environment(\.kpWatchHistory) private var history
    @Environment(\.kpMetrics) private var metrics
    @State private var isExpanded = false
    /// The widest mark among the rows shown («Не просмотрено», «Просмотрено 27 сентября»): the marks' column is that
    /// wide in every row, so it lines up and leaves no gap before the arrows.
    @State private var statusWidth: CGFloat = 0

    /// Parts before «Показать все».
    private static let shortCount = 6

    var body: some View {
        let marks = titleMarks
        VStack(alignment: .leading, spacing: metrics.stackGap) {
            HStack(alignment: .firstTextBaseline) {
                KPSectionTitle(title: "Франшиза", count: parts.count)
                Spacer()
                if parts.count > Self.shortCount {
                    KPLinkButton(title: isExpanded ? "Свернуть" : "Показать все") {
                        withAnimation(.snappy) { isExpanded.toggle() }
                    }
                }
            }

            VStack(spacing: 4) {
                ForEach(parts.prefix(isExpanded ? parts.count : Self.shortCount)) { part in
                    let id = part.current ? currentId : part.franchiseId?.id
                    FranchiseRow(part: part, status: WatchedStatus(mark: id.flatMap { marks[$0] }, history: history[id]), statusWidth: statusWidth) { width in
                        if width > statusWidth { statusWidth = width }
                    }
                }
            }
        }
        // The title and «Показать все» as wide as the rows, as «Выход серий» has them.
        .frame(maxWidth: 900, alignment: .leading)
        .padding(.horizontal, KP.gutter)
    }
}

/// One part of the franchise: its place, name, year and rating, whether it's watched and when; this title marked, the
/// others open.
private struct FranchiseRow: View {
    let part: MovieFranchisePart
    let status: WatchedStatus
    /// The marks' column, as wide as the widest of them (see `FranchiseSection.statusWidth`).
    let statusWidth: CGFloat
    let reportStatusWidth: (CGFloat) -> Void
    @State private var hover = false

    var body: some View {
        if !part.current, let movieId = part.franchiseId {
            KPRouteLink(route: .details(MovieSimple(movieId: movieId, name: part.name))) {
                row
            }
            .buttonStyle(.plain)
            .kpHover($hover)
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            Text(verbatim: "\(part.position)")
                .font(KP.font(12, .bold))
                .foregroundStyle(part.current ? KP.ink : KP.fg70)
                .frame(width: 24, height: 24)
                .background(Circle().fill(part.current ? KP.fg : KP.chip))
            Text(verbatim: part.name)
                .font(KP.font(14, part.current ? .bold : .medium))
                .foregroundStyle(part.current || hover ? KP.fg : KP.fg80)
                .lineLimit(1)
            Spacer(minLength: 12)
            // Columns of fixed width, held to the right: the years, ratings and marks line up from row to row, whether
            // or not a part has a rating (an empty column keeps its width).
            Text(verbatim: part.year)
                .font(KP.font(13, .medium).monospacedDigit())
                .foregroundStyle(KP.fg38)
                .frame(width: 40, alignment: .trailing)
            ZStack {
                if let rating = part.rating {
                    KPBadge(text: KP.ratingText(rating), color: KP.ratingColor(rating))
                }
            }
            .frame(width: 40)
            HStack(spacing: 7) {
                Image(systemName: status.watched ? "eye" : "eye.slash").frame(width: 20)
                Text(verbatim: status.watched ? WatchedStatus.text(status.date) : "Не просмотрено")
                    .lineLimit(1)
            }
            .font(KP.font(13, .medium))
            .foregroundStyle(status.watched ? KP.fg : KP.fg55)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { reportStatusWidth($0) }
            .frame(width: statusWidth > 0 ? statusWidth : nil, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(KP.fg38)
                .opacity(!part.current && part.franchiseId != nil ? 1 : 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(part.current ? KP.surfaceHigh : hover ? KP.surface : KP.surface.opacity(0.6)))
        .contentShape(Rectangle())
    }
}
