import ComposableArchitecture
import SwiftUI

/// «Новые серии» in the sidebar: what came out, day by day; the series you follow first in each day, marked. «Мои» keeps
/// only the series you follow or have in «Досмотреть».
struct NewEpisodesView: View {
    let store: StoreOf<SeriesUpdatesFeature>

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                KPScreenHeader(title: "Новые серии", subtitle: "Что вышло за последние дни") { filter }
                days
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kpBelowTopBar()
            .padding(.bottom, metrics.screenBottom)
        }
        .kpReportsScrolling()
        .background {
            Button("") { store.send(.onAppear) }
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
        }
        .onAppear { store.send(.onAppear) }
        .kpScreenBackground()
    }

    @ViewBuilder
    private var filter: some View {
        if let all = store.seriesUpdates.data {
            KPPill(title: "Все", detail: "\(all.reduce(0) { $0 + $1.releasedEpisodes.count })", selected: !store.onlyMine) {
                store.send(.onlyMineChanged(false), animation: .smooth(duration: 0.25))
            }
            KPPill(title: "Мои", detail: "\(all.reduce(0) { $0 + $1.releasedEpisodes.filter(store.state.isMine).count })", selected: store.onlyMine) {
                store.send(.onlyMineChanged(true), animation: .smooth(duration: 0.25))
            }
        }
    }

    private var days: some View {
        Group {
            if let error = store.seriesUpdates.error {
                KPErrorView(error: error) { store.send(.reload) }
                    .frame(height: 320)
            } else if let all = store.seriesUpdates.data {
                let groups = store.state.visibleGroups(all)
                if groups.isEmpty {
                    KPEmptyView(
                        message: store.onlyMine ? "Из ваших сериалов за эти дни ничего не вышло" : "Пока ничего нового",
                        symbol: "bell.slash"
                    )
                    .frame(height: 320)
                } else {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            DaySection(group: group, isExpanded: store.onlyMine || index < 2, isWatched: store.state.isWatched)
                        }
                    }
                    // Another filter, other days open.
                    .id(store.onlyMine)
                }
            } else {
                KPLoadingView().frame(height: 320)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, KP.gutter)
    }
}

private struct DaySection: View {
    let group: SeriesUpdateGroup
    @State var isExpanded: Bool
    let isWatched: (SeriesUpdateItem) -> Bool

    private var items: [SeriesUpdateItem] {
        group.releasedEpisodes.filter(\.tracked) + group.releasedEpisodes.filter { !$0.tracked }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(verbatim: group.date)
                        .font(KP.font(16, .bold))
                        .foregroundStyle(KP.fg)
                    Text(verbatim: "\(group.releasedEpisodes.count)")
                        .font(KP.font(13, .semibold))
                        .foregroundStyle(KP.fg38)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(KP.fg55)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 2) {
                    ForEach(items) { item in
                        UpdateRow(item: item, isWatched: isWatched(item))
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

private struct UpdateRow: View {
    let item: SeriesUpdateItem
    /// Watched already (this Mac's history, or the site's for a series never played here): a tick, and the row dims.
    let isWatched: Bool
    @State private var hover = false

    var body: some View {
        KPRouteLink(route: .details(MovieSimple(movieId: item.seriesId, name: item.seriesName))) {
            HStack(alignment: .center, spacing: 12) {
                if isWatched {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(KP.fg55)
                        .frame(width: 7, height: 7)
                } else {
                    Circle()
                        .fill(item.tracked ? KP.sun : .clear)
                        .frame(width: 7, height: 7)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.seriesName)
                        .font(KP.font(14.5, item.tracked ? .bold : .medium))
                        .foregroundStyle(item.tracked ? KP.fg : KP.fg80)
                        .lineLimit(1)
                    Text(verbatim: item.season.trimmingCharacters(in: CharacterSet(charactersIn: "() ")))
                        .font(KP.font(12.5))
                        .foregroundStyle(KP.fg38)
                        .lineLimit(1)
                }
                Spacer(minLength: 10)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(verbatim: item.releasedEpisode)
                        .font(KP.font(13, .semibold))
                        .foregroundStyle(KP.fg70)
                        .multilineTextAlignment(.trailing)
                    if !item.chosenVoiceActing.isEmpty {
                        Text(verbatim: item.chosenVoiceActing.trimmingCharacters(in: CharacterSet(charactersIn: "() ")))
                            .font(KP.font(11.5, .semibold))
                            .foregroundStyle(item.isChosenVoiceActingPremium ? KP.fg : KP.fg55)
                            .padding(.horizontal, item.isChosenVoiceActingPremium ? 7 : 0)
                            .padding(.vertical, item.isChosenVoiceActingPremium ? 2 : 0)
                            .background {
                                if item.isChosenVoiceActingPremium {
                                    Capsule().fill(Const.premiumGradient)
                                }
                            }
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(KP.fg38)
                    .opacity(hover ? 1 : 0)
            }
            .opacity(isWatched && !hover ? 0.55 : 1)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover ? KP.surfaceHigh : KP.surface.opacity(0.6)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
        .animation(.snappy(duration: 0.15), value: hover)
    }
}
