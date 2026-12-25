import Defaults
import SQLiteData
import SwiftUI

/// «История» in the sidebar: what was watched and when, by day, the latest first, each film and episode once; and
/// «Итоги», what it adds up to. What was chosen of an import from MyShows is in both.
struct HistoryPage: View {
    private enum Part { case viewings, recap }

    /// The lines a menu's action is about: one, or a series' of a day.
    private struct Chosen: Identifiable {
        let lines: [HistoryLine]
        var id: String { lines.map(\.id).joined(separator: ",") }
    }

    /// What the list is put together for.
    private struct Ask: Equatable {
        let filter: Filter
        let query: String
        let version: Int
    }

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

        func lines(_ content: HistoryContent) -> [HistoryLine] {
            switch self {
            case .all: content.all
            case .series: content.series
            case .films: content.films
            }
        }

        /// Titles, not episodes: how many of those, the header says.
        func count(_ counts: HistoryCounts) -> Int {
            switch self {
            case .all: counts.titles
            case .series: counts.series
            case .films: counts.films
            }
        }

        func text(_ counts: HistoryCounts) -> String? {
            switch self {
            case .all: counts.text
            case .series: counts.seriesText
            case .films: counts.filmsText
            }
        }
    }

    @FetchAll(Viewing.where { !$0.isDeleted }.order { $0.endedAt.desc() }) private var viewings: [Viewing]
    @FetchAll(ImportedTitle.all) private var titles: [ImportedTitle]
    @FetchAll(ImportedEpisode.all) private var episodes: [ImportedEpisode]
    @Default(.originalNames) private var originals
    @Default(.importAnswers) private var answers
    @Default(.syncedImports) private var synced
    @Default(.addedImports) private var added
    @Default(.historyEdits) private var edits
    @Default(.lateMarks) private var lateRules
    @Default(.siteList) private var siteList
    @State private var late: [LateTitle] = []
    @Default(.historyAccount) private var account
    @State private var redated: Chosen?
    @State private var deleted: Chosen?
    @State private var isDeleting = false
    @Environment(\.kpMetrics) private var metrics
    @State private var part = Part.viewings
    @State private var filter = Filter.all
    /// nil until it's put together for the first time.
    @State private var content: HistoryContent?
    /// How many times it was.
    @State private var version = 0
    @State private var shown: HistoryShown?
    @State private var asked: Ask?
    @State private var changes = 0
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Bindable private var list = HistoryListState.shared

    private var isEmpty: Bool { content.map { $0.all.isEmpty && !$0.hasImported } ?? false }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: metrics.sectionGap - 6) {
                KPScreenHeader(title: "История", subtitle: subtitle) {
                    if content != nil, !isEmpty {
                        if part == .viewings { HistorySearchField(query: $list.query) }
                        KPPill(title: "Просмотры", selected: part == .viewings) { part = .viewings }.fixedSize()
                        KPPill(title: "Итоги", selected: part == .recap) { part = .recap }.fixedSize()
                    }
                }

                ImportPanel(titles: titles, episodes: episodes)
                LateMarksCard(late: late)

                if let content, !isEmpty {
                    if part == .recap {
                        RecapView(content: content)
                    } else {
                        viewingsList(content)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kpBelowTopBar()
            .padding(.bottom, metrics.screenBottom)
        }
        .overlay {
            if isEmpty {
                KPEmptyView(message: "Здесь появится всё, что вы посмотрите", symbol: "clock")
                    .allowsHitTesting(false)
            }
        }
        .kpScreenBackground()
        .background { journalWatcher }
        .background { settingsWatcher }
        .onChange(of: account, initial: true) { list.use(account) }
        .task(id: Ask(filter: filter, query: list.query, version: version)) { await show() }
        .task(id: changes) { await load() }
        .task(id: content.map { !$0.questions.isEmpty } ?? false) { await ImportedNames.load { content?.questions ?? [] } }
    }

    // Two short chains: one long one takes the compiler seconds.
    private var journalWatcher: some View {
        Color.clear
            .onChange(of: viewings) { changes += 1 }
            .onChange(of: titles) { changes += 1 }
            .onChange(of: episodes) { changes += 1 }
            .onChange(of: originals) { changes += 1 }
            .onChange(of: siteList) { changes += 1 }
    }

    private var settingsWatcher: some View {
        Color.clear
            .onChange(of: answers) { changes += 1 }
            .onChange(of: synced) { changes += 1 }
            .onChange(of: added) { changes += 1 }
            .onChange(of: edits) { changes += 1 }
            .onChange(of: lateRules) { changes += 1 }
    }

    private func load() async {
        // Several changes at once are one.
        if content != nil { try? await Task.sleep(for: .milliseconds(200)) }
        guard !Task.isCancelled else { return }
        let (viewings, titles, episodes, originals, answers, synced, added, edits, rules) = (viewings, titles, episodes, originals, answers, synced, added, edits, lateRules)
        let new = await Task.detached(priority: .userInitiated) { HistoryContent(viewings: viewings, titles: titles, episodes: episodes, originals: originals, answers: answers, synced: synced, added: added, edits: edits, late: rules) }.value
        guard !Task.isCancelled else { return }
        content = new
        version += 1
        guard !titles.isEmpty else { return late = [] }
        let (list, at) = (siteList, Defaults[.siteListAt])
        let days = await Task.detached(priority: .utility) {
            ImportedHistory.days(viewings, titles, episodes, originals: originals, answers: answers, synced: synced, site: ImportedHistory.siteMarks(list, at: at > 0 ? Date(timeIntervalSince1970: at) : .now, synced: synced))
        }.value
        if !Task.isCancelled { late = days.late }
    }

    /// Away from the screen: it may be thousands of lines.
    private func show() async {
        guard let content else { return }
        let ask = Ask(filter: filter, query: list.query, version: version)
        // While it's typed.
        if let asked, asked.query != ask.query, !ask.query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
        guard !Task.isCancelled else { return }
        let lines = ask.filter.lines(content)
        let new = await Task.detached(priority: .userInitiated) { HistoryShown(lines, content, HistorySearch(ask.query)) }.value
        guard !Task.isCancelled else { return }
        let isNarrowed = ask.filter != .all || new.isSearch
        // Another filter or search: what's found is in sight.
        if asked?.filter != ask.filter || asked?.query != ask.query || list.folds.isNarrowed != isNarrowed { list.folds.narrow(isNarrowed) }
        (shown, asked) = (new, ask)
    }

    private var subtitle: String? {
        guard let content, !isEmpty else { return nil }
        if part == .viewings, let shown, shown.isSearch { return HistorySearch.found(series: shown.series, films: shown.films) }
        guard part == .recap else { return filter.text(content.counts) }
        return content.hasImported ? "Что вы посмотрели и отметили в КиноЗале на этом Mac, и добавленное из файла" : "Что вы посмотрели и отметили в КиноЗале на этом Mac"
    }

    @ViewBuilder
    private func viewingsList(_ content: HistoryContent) -> some View {
        FlowLayout(spacing: 8) {
            // Nothing of a kind: nothing is said of it.
            ForEach(Filter.allCases.filter { $0 == filter || $0.count(content.counts) > 0 }) { item in
                KPPill(title: item.title, detail: item.count(content.counts).grouped, selected: filter == item) { filter = item }
            }
        }
        .padding(.horizontal, KP.gutter)

        if let shown, shown.isSearch, shown.days.isEmpty {
            HistoryNothingFound(query: asked?.query ?? "") { list.query = "" }
        }

        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(shown?.days ?? []) { section($0) }
        }
        .padding(.horizontal, KP.gutter)
        .sheet(item: $redated) { HistoryEditSheet(lines: $0.lines) }
        .alert(Text(verbatim: "Удалить из «Истории»?"), isPresented: $isDeleting, presenting: deleted) { chosen in
            Button(role: .cancel) {} label: { Text(verbatim: "Отмена") }
            Button(role: .destructive) {
                var edits = Defaults[.historyEdits]
                for line in chosen.lines { edits[line.key] = HistoryEdit.deleted(now: .now) }
                Defaults[.historyEdits] = edits
            } label: { Text(verbatim: chosen.lines.count > 1 ? "Удалить: \(chosen.lines.count)" : "Удалить") }
        } message: { chosen in
            let isOne = chosen.lines.count == 1
            Text(verbatim: "\(chosen.lines.fullName)\n\n\(isOne ? "Запись пропадёт" : "Записи этого дня пропадут") из «Истории» и «Итогов». Галочки и место просмотра останутся, на сайте и в MyShows ничего не изменится.")
        }
    }

    @ViewBuilder
    private func section(_ day: HistoryDay<HistoryLine>) -> some View {
        let entries = shown?.entries[day.id] ?? []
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

    private func rows(_ entries: [HistoryEntry<HistoryLine>]) -> some View {
        ForEach(entries) { entry in
            HistoryRow(entry: entry, isOpen: list.opened.contains(entry.id) != (shown?.opened.contains(entry.id) ?? false)) {
                KPFolding.toggle(isStill: isStill || entry.items.count > KPFolding.mostMoving) { list.opened.formSymmetricDifference([entry.id]) }
            } redate: { redated = Chosen(lines: $0) } delete: {
                deleted = Chosen(lines: $0)
                isDeleting = true
            }
        }
    }

    private func title(_ day: Date) -> String {
        let text = ReleaseDay.past(day, now: .now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// A film, an episode, or a series' episodes of a day: the title (a click opens its page, when it's known on the site),
/// what of it, when and how far.
private struct HistoryRow: View {
    let entry: HistoryEntry<HistoryLine>
    let isOpen: Bool
    let toggle: () -> Void
    let redate: ([HistoryLine]) -> Void
    let delete: ([HistoryLine]) -> Void

    var body: some View {
        if let latest = entry.items.last {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    link(latest) {
                        HistoryLabel(poster: latest.poster, isSeries: latest.isSeries, name: latest.name, detail: entry.isGroup ? entry.text : latest.detail, facts: entry.isGroup ? entry.facts() : latest.facts)
                    }
                    if entry.isGroup { HistoryFoldButton(name: latest.name, isOpen: isOpen, toggle: toggle) }
                    menu(entry.items)
                }
                .contextMenu { actions(entry.items) }
                if entry.isGroup {
                    KPFold(isOpen: isOpen) {
                        LazyVStack(spacing: 0) {
                            ForEach(entry.items) { line in
                                HStack(spacing: 8) {
                                    link(line) { HistoryEpisodeLabel(name: line.detail, facts: line.facts) }
                                    menu([line])
                                }
                                .contextMenu { actions([line]) }
                            }
                        }
                        .padding(.top, 8)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
        }
    }

    @ViewBuilder
    private func link(_ line: HistoryLine, @ViewBuilder _ label: @escaping () -> some View) -> some View {
        if let movie = line.movie {
            KPRouteLink(route: .details(movie)) { label() }
                .buttonStyle(.plain)
        } else {
            label()
                .accessibilityElement(children: .combine)
        }
    }

    private func menu(_ lines: [HistoryLine]) -> some View {
        Menu { actions(lines) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(KP.fg55)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Изменить дату или удалить")
        .accessibilityLabel(Text(verbatim: "Действия: \(lines.fullName)"))
    }

    @ViewBuilder
    private func actions(_ lines: [HistoryLine]) -> some View {
        let isOne = lines.count == 1
        Button { redate(lines) } label: { Label { Text(verbatim: isOne ? "Изменить дату…" : "Изменить дату всех серий за день…") } icon: { Image(systemName: "calendar") } }
        Button(role: .destructive) { delete(lines) } label: { Label { Text(verbatim: isOne ? "Удалить из «Истории»…" : "Удалить серии за день из «Истории»…") } icon: { Image(systemName: "trash") } }
    }
}

extension [HistoryLine] {
    /// «Name · 1 сезон, 5 серия», «Name · 1 сезон, серии 1–5».
    var fullName: String {
        guard count > 1, let first else { return first?.fullName ?? "" }
        return "\(first.name) · \(HistoryText.episodes(map { ($0.season, $0.episode) }))"
    }
}

/// The poster, the name and two lines under it.
struct HistoryLabel: View {
    let poster: String
    let isSeries: Bool
    let name: String
    let detail: String
    let facts: String

    var body: some View {
        HStack(spacing: 14) {
            HistoryPoster(url: poster, isSeries: isSeries)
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

/// A small poster; a symbol for what has none (imported and not found on the site).
struct HistoryPoster: View {
    let url: String
    let isSeries: Bool

    var body: some View {
        if url.isEmpty {
            KP.chip.overlay {
                Image(systemName: isSeries ? "tv" : "film")
                    .foregroundStyle(KP.fg38)
            }
            .accessibilityHidden(true)
        } else {
            KPRemoteImage(url: url, downsample: KP.cardPosterPixels())
        }
    }
}
