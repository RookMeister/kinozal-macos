import Defaults
import SQLiteData
import SwiftUI

/// «История» in the sidebar: what was watched and when, by day, the latest first; each film and episode once.
struct HistoryPage: View {
    private enum Filter: CaseIterable, Identifiable {
        case all, series, films

        var id: Self { self }

        var title: String {
            switch self {
            case .all: "Все"
            case .series: "Сериалы"
            case .films: "Фильмы"
            }
        }

        func includes(_ viewing: Viewing) -> Bool {
            switch self {
            case .all: true
            case .series: viewing.isSeries
            case .films: !viewing.isSeries
            }
        }
    }

    @FetchAll(Viewing.where { !$0.isDeleted }.order { $0.endedAt.desc() }) private var all: [Viewing]
    @Environment(\.kpMetrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Default(.historyAccount) private var account
    @State private var filter = Filter.all
    /// Put together when something changes, not each time a day is folded.
    @State private var viewings: [Viewing] = []
    @State private var days: [HistoryDay<Viewing>] = []
    @State private var entries: [Date: [HistoryEntry<Viewing>]] = [:]
    /// By the viewing's id: what it's found by.
    @State private var words: [String: HistorySearch.Words] = [:]
    /// The entries found by the name of an episode: they're shown opened.
    @State private var openedHere: Set<String> = []
    /// What the days shown were looked through for.
    @State private var sought = ""
    @Bindable private var list = HistoryListState.shared

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                KPScreenHeader(title: "История", subtitle: subtitle) {
                    if !viewings.isEmpty { HistorySearchField(query: $list.query) }
                }

                if !viewings.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(Filter.allCases) { item in
                            KPPill(title: item.title, detail: "\(viewings.count(where: item.includes))", selected: filter == item) {
                                filter = item
                            }
                        }
                    }
                    .padding(.horizontal, KP.gutter)
                }

                if days.isEmpty, HistorySearch(sought) != nil {
                    HistoryNothingFound(query: sought) { list.query = "" }
                }

                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(days) { section($0) }
                }
                .padding(.horizontal, KP.gutter)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kpBelowTopBar()
            .padding(.bottom, metrics.screenBottom)
        }
        .overlay {
            if viewings.isEmpty, all.isEmpty {
                KPEmptyView(message: "Здесь появится всё, что вы посмотрите", symbol: "clock")
            }
        }
        .kpScreenBackground()
        .onChange(of: account, initial: true) {
            list.use(account)
        }
        .onChange(of: all, initial: true) {
            viewings = Viewing.oncePerItem(all)
            words = [:]
            show()
        }
        .onChange(of: filter) { show(isNew: true) }
        .task(id: list.query) {
            guard list.query != sought else { return }
            // While it's typed.
            if !list.query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            if !Task.isCancelled { show(isNew: true) }
        }
    }

    private var subtitle: String? {
        guard !viewings.isEmpty else { return nil }
        let shown = days.lazy.flatMap(\.items)
        guard HistorySearch(sought) != nil else { return shown.count.counted("просмотр", "просмотра", "просмотров") }
        return HistorySearch.found(series: Set(shown.filter(\.isSeries).map(\.titleId)).count, films: Set(shown.filter { !$0.isSeries }.map(\.titleId)).count)
    }

    /// `isNew`: another filter or search, so what's found is in sight.
    private func show(isNew: Bool = false) {
        sought = list.query
        let search = HistorySearch(sought)
        if isNew || (search != nil || filter != .all) != list.folds.isNarrowed { list.folds.narrow(search != nil || filter != .all) }
        if search != nil, words.isEmpty { words = Dictionary(uniqueKeysWithValues: viewings.map { ($0.id, HistorySearch.Words([$0.name])) }) }
        var byEpisode: Set<String> = []
        days = HistoryDay.all(viewings.filter { viewing in
            guard filter.includes(viewing) else { return false }
            guard let search else { return true }
            guard let title = words[viewing.id], let match = search.match(title: title, episode: nil) else { return false }
            if match == .episode { byEpisode.insert(viewing.id) }
            return true
        })
        entries = Dictionary(uniqueKeysWithValues: days.map { ($0.id, HistoryEntry.all($0)) })
        openedHere = byEpisode.isEmpty ? [] : Set(entries.values.joined().filter { $0.items.contains { byEpisode.contains($0.id) } }.map(\.id))
    }

    @ViewBuilder
    private func section(_ day: HistoryDay<Viewing>) -> some View {
        let entries = entries[day.id] ?? []
        let isLong = entries.count > KPFolding.mostMoving
        VStack(alignment: .leading, spacing: 0) {
            KPDayHeader(title: title(day.id), count: day.items.count, isOpen: list.folds.isOpen(day.id)) {
                KPFolding.toggle(isStill: isStill || isLong) { list.folds.toggle(day.id) }
            }
            .padding(.top, 14)
            KPFold(isOpen: list.folds.isOpen(day.id)) {
                Group {
                    // A long day isn't laid out all at once.
                    if isLong { LazyVStack(spacing: 8) { rows(entries) } } else { VStack(spacing: 8) { rows(entries) } }
                }
                .padding(.top, 10)
            }
            .padding(.bottom, 8)
        }
    }

    private func rows(_ entries: [HistoryEntry<Viewing>]) -> some View {
        ForEach(entries) { entry in
            if entry.isGroup {
                ViewingGroupRow(entry: entry, isOpen: list.opened.contains(entry.id) != openedHere.contains(entry.id)) {
                    KPFolding.toggle(isStill: isStill || entry.items.count > KPFolding.mostMoving) { list.opened.formSymmetricDifference([entry.id]) }
                }
            } else if let viewing = entry.items.first {
                ViewingRow(viewing: viewing)
            }
        }
    }

    private func title(_ day: Date) -> String {
        let text = ReleaseDay.past(day, now: .now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// A viewing: the title (a click opens its page), what of it, when and how far.
private struct ViewingRow: View {
    let viewing: Viewing

    var body: some View {
        KPRouteLink(route: .details(viewing.movie)) {
            HistoryLabel(poster: viewing.poster, name: viewing.name, detail: viewing.detail, facts: viewing.facts)
        }
        .buttonStyle(.plain)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
    }
}

/// The episodes of a series seen in a day: on one line, and each by itself when it's opened.
private struct ViewingGroupRow: View {
    let entry: HistoryEntry<Viewing>
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        if let latest = entry.items.last {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    KPRouteLink(route: .details(latest.movie)) {
                        HistoryLabel(poster: latest.poster, name: latest.name, detail: entry.text, facts: entry.facts())
                    }
                    .buttonStyle(.plain)
                    HistoryFoldButton(name: latest.name, isOpen: isOpen, toggle: toggle)
                }
                KPFold(isOpen: isOpen) {
                    LazyVStack(spacing: 0) {
                        ForEach(entry.items) { episode($0) }
                    }
                    .padding(.top, 8)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
        }
    }

    private func episode(_ viewing: Viewing) -> some View {
        KPRouteLink(route: .details(viewing.movie)) {
            HistoryEpisodeLabel(name: viewing.detail, facts: viewing.facts)
        }
        .buttonStyle(.plain)
    }
}

/// The poster, the name and two lines under it.
struct HistoryLabel: View {
    let poster: String
    let name: String
    let detail: String
    let facts: String

    var body: some View {
        HStack(spacing: 14) {
            KPRemoteImage(url: poster, downsample: KP.cardPosterPixels())
                .frame(width: 40, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: name)
                    .font(KP.font(14, .semibold))
                    .foregroundStyle(KP.fg)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(KP.font(12.5))
                        .foregroundStyle(KP.fg55)
                }
                Text(verbatim: facts)
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg38)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }
}

/// An episode of an opened entry, under the series' name.
struct HistoryEpisodeLabel: View {
    let name: String
    let facts: String

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: name)
                .font(KP.font(12.5, .medium))
                .foregroundStyle(KP.fg80)
            Spacer(minLength: 8)
            Text(verbatim: facts)
                .font(KP.font(12))
                .foregroundStyle(KP.fg38)
        }
        .lineLimit(1)
        .padding(.leading, 54)
        .padding(.trailing, 8)
        .frame(minHeight: 30)
        .contentShape(Rectangle())
    }
}

/// Opens an entry's episodes, apart from the title's own press.
struct HistoryFoldButton: View {
    let name: String
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            KPFoldArrow(isOpen: isOpen, size: 11)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Скрыть серии" : "Показать серии")
        .accessibilityLabel(Text(verbatim: "Серии: \(name)"))
        .accessibilityValue(Text(verbatim: isOpen ? "Раскрыто" : "Свёрнуто"))
    }
}

private extension Viewing {
    /// «14:00 · досмотрено», «14:20 · отмечено вручную», «остановились на 12:34 из 23:39».
    var facts: String {
        let how = finished ? "досмотрено" : duration > 0 ? "остановились на \(clock(position)) из \(clock(duration))" : "не досмотрено"
        switch source {
        case .site: return "С сайта, время неизвестно"
        case .manual: return "\(HistoryText.time(end)) · отмечено вручную"
        case .mac, .player, .place: return "\(HistoryText.time(end)) · \(how)"
        }
    }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
