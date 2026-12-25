import Defaults
import Dependencies
import SQLiteData
import SwiftUI

/// «Что добавить из файла», a window of its own like the settings: the site's answers, and what's chosen of them.
/// Nothing is chosen to begin with. No button answers to the return key or the space bar: what they'd start can't be undone.
struct ImportChoiceView: View {
    @FetchAll(ImportedTitle.all) private var titles: [ImportedTitle]
    @FetchAll(ImportedEpisode.all) private var episodes: [ImportedEpisode]
    @FetchAll(Viewing.where { !$0.isDeleted }) private var viewings: [Viewing]
    @Default(.isLoggedIn) private var isLoggedIn
    @Default(.historyAccount) private var account
    @Default(.importCheckRuns) private var checks
    @Default(.importSyncRuns) private var sends
    @Default(.sentImports) private var records
    @Default(.addedImports) private var added
    @Default(.historyEdits) private var edits
    @Default(.syncedImports) private var synced
    @Default(.lateMarks) private var lateRules
    @Default(.siteList) private var siteList
    @Default(.waitingSiteMarks) private var waitingMarks
    @Default(.waitingTicks) private var waitingTicks
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @Dependency(\.appRouter) private var appRouter
    @State private var sync = ImportSync.shared
    /// nil until it's put together for the first time.
    @State private var choice: ImportChoice?
    /// Whose choice it is: one account's ticks never pass to the same titles of another.
    @State private var owner: String?
    /// What has two days, for the tab «Разные даты».
    @State private var days = ImportedHistory.Days()
    @State private var lateQuestion: LateQuestion?
    @Default(.siteSeasons) private var siteSeasons
    /// What's said of a refusal follows them.
    @Default(.importTurns) private var turns
    @Default(.siteBan) private var siteBan
    /// The rows opened to see the seasons.
    @State private var opened: Set<String> = []
    @State private var linking: ImportedTitle?
    @State private var numbering: ImportedTitle?
    @State private var splitting: ImportedTitle?
    /// It's about the whole series, with its seasons that are linked already.
    @State private var gathers = false
    /// The page the sheet begins with.
    @State private var linkingTo: MovieSimple?
    /// Opened when the sheet that asked for it is gone.
    @State private var splitNext: ImportedTitle?
    @Default(.importParts) private var parts
    @Default(.importSeasonCards) private var seasonCards
    @State private var isPairingAll = false
    /// The one just linked: where it got to is shown.
    @State private var placed: ImportedTitle?
    @State private var changes = 0
    @State private var pickingAll: HistoryEdit.Pick?
    @State private var isPickingAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if let choice { content(choice) } else { Spacer() }
        }
        .padding(.horizontal, 32)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .frame(minWidth: 740, idealWidth: 820, maxWidth: 1240, minHeight: 560, idealHeight: 720, maxHeight: .infinity, alignment: .topLeading)
        .background(KP.bg)
        .ignoresSafeArea()
        .containerBackground(KP.bg, for: .window)
        .kpFocusRingOnTab()
        .onExitCommand(perform: close)
        .onAppear(perform: update)
        .task { await sync.link(account: account) }
        .background { sentWatcher }
        .background { datesWatcher }
        .background { linkSheets }
        .background { partSheets }
        .onChange(of: titles) { update() }
        .onChange(of: episodes) { update() }
        .onChange(of: choice?.chosen) { if let choice, owner == account { sync.ticked = (owner, choice.chosen) } }
        // Another's answers aren't for this one.
        .onChange(of: account) { close() }
        .onChange(of: isLoggedIn) { if !isLoggedIn { close() } }
        .onDisappear { choice = nil }
    }

    /// Apart from `body`: the compiler doesn't cope with them all in one.
    private var sentWatcher: some View {
        Color.clear
            .onChange(of: records) { update() }
            .onChange(of: siteSeasons) { update() }
            .onChange(of: viewings) { update() }
            .onChange(of: added) { update() }
            .onChange(of: waitingMarks) { update() }
            .onChange(of: waitingTicks) { update() }
            .onChange(of: sync.opens, initial: true) {
                guard let section = sync.opens else { return }
                sync.opens = nil
                if choice == nil { update() }
                show(section)
            }
    }

    private var datesWatcher: some View {
        Color.clear
            .onChange(of: edits) { update() }
            .onChange(of: lateRules) { update() }
            .onChange(of: siteList) { changes += 1 }
            .sheet(item: $lateQuestion) { LateMarksSheet(open: $0.open) }
            .onChange(of: viewings) { changes += 1 }
            .onChange(of: titles) { changes += 1 }
            .onChange(of: synced) { changes += 1 }
            .task(id: changes) {
                // Several changes at once are one.
                if changes > 0 { try? await Task.sleep(for: .milliseconds(500)) }
                guard !Task.isCancelled else { return }
                let (viewings, titles, episodes, synced, account) = (viewings, titles, episodes, synced, account)
                let (originals, answers) = (Defaults[.originalNames], Defaults[.importAnswers])
                let (list, at) = (siteList, Defaults[.siteListAt])
                let new = await Task.detached(priority: .userInitiated) {
                    ImportedHistory.days(viewings, titles, episodes, originals: originals, answers: answers, synced: synced, site: ImportedHistory.siteMarks(list, at: at > 0 ? Date(timeIntervalSince1970: at) : .now, synced: synced))
                }.value
                guard !Task.isCancelled, account == self.account else { return }
                days = new
                update()
            }
            .alert(Text(verbatim: "Выбрать для всех показанных?"), isPresented: $isPickingAll, presenting: pickingAll) { pick in
                Button(role: .cancel) {} label: { Text(verbatim: "Отмена") }
                Button { decide(choice?.undecided ?? [], pick) } label: { Text(verbatim: "Выбрать") }
            } message: { pick in
                Text(verbatim: ImportText.pickAll(choice?.undecided.count ?? 0, fromFile: pick == .file))
            }
    }

    private var linkSheets: some View {
        Color.clear
            .sheet(item: $linking) {
                (splitting, splitNext) = (splitNext, nil)
            } content: { title in
                let own = gathers ? ImportSync.whole(title.id, episodes, parts) : episodes.filter { $0.title == title.id }
                let ids = Set(gathers ? parts.values.filter { $0.parent == title.id }.map(\.id) + [title.id] : [title.id])
                ImportLinkSheet(title: title, inFile: ImportedHistory.inFile(title, own), isAdded: added.keys.contains(where: ids.contains) || title.sync == ImportSync.State.sent.rawValue,
                                seasons: title.isSeries ? ImportSync.seasons(own, part: parts[title.id]) : [],
                                taken: { ImportSync.taken($0, except: ids, titles, episodes) }, start: linkingTo, open: present,
                                split: parts[title.id] != nil || !title.isSeries ? nil : { splitNext = title }) { new, page, said in
                    take(title, new, page, said, gathers: gathers)
                }
            }
            .background {
                Color.clear.sheet(item: $numbering) { title in
                    let last = lastInFile(title)
                    ImportEpisodeSheet(title: title, places: episodes.filter { $0.title == title.id }.compactMap { LateMarks.place($0.season, $0.episode) }, inFile: ImportedHistory.inFile(title, episodes.filter { $0.title == title.id }), last: last, isPart: parts[title.id] != nil) { place in
                        if parts[title.id] != nil {
                            guard owner == account, let last else { return }
                            placed = title
                            let account = account
                            Task { await sync.number(title.id, last: last, as: place, account: account) }
                            return
                        }
                        link(title, ImportLink(titleId: title.titleId, path: title.path, poster: title.poster).with(place, for: last))
                    }
                }
            }
    }

    private var partSheets: some View {
        Color.clear
            .sheet(item: $splitting) { title in
                ImportPartsSheet(title: title, lines: episodes.filter { $0.title == title.id }, cards: seasonCards[title.id] ?? [], siteName: siteList.first { $0.watchLaterId.id == title.titleId }?.name,
                                 taken: { ImportSync.taken($0, except: [title.id], titles, episodes) }, open: present) { pairs in
                    split(title, pairs)
                }
            }
            .onChange(of: seasonCards) { update() }
            .onChange(of: parts) { update() }
            .alert(Text(verbatim: "Связать сезоны у показанных?"), isPresented: $isPairingAll) {
                Button(role: .cancel) {} label: { Text(verbatim: "Отмена") }
                Button { pairShown() } label: { Text(verbatim: "Связать") }
            } message: {
                let shown = choice?.shown.filter { !$0.pairs.isEmpty } ?? []
                Text(verbatim: "\(shown.count.counted("сериал", "сериала", "сериалов")), \(shown.reduce(0) { $0 + $1.pairs.count }.counted("сезон", "сезона", "сезонов")). Каждый сезон станет отдельной строкой со своей карточкой и сверится с сайтом. На сайт ничего не уйдёт, связь можно убрать.")
            }
    }

    private func pairs(_ id: String) -> [(part: ImportPart, link: ImportLink)] {
        guard let title = titles.first(where: { $0.id == id }) else { return [] }
        return ImportSync.pairs(title, episodes.filter { $0.title == id }, seasonCards[id] ?? [])
    }

    private func pairShown() {
        guard owner == account, let choice else { return }
        let all = choice.shown.filter { !$0.pairs.isEmpty }.flatMap { pairs($0.id) }
        let account = account
        Task { await sync.split(all, account: account) }
    }

    private func split(_ title: ImportedTitle, _ pairs: [(part: ImportPart, link: ImportLink)]) {
        guard owner == account else { return }
        let account = account
        Task { await sync.split(pairs, account: account) }
    }

    private func take(_ title: ImportedTitle, _ link: ImportLink, _ page: MovieDetailed, _ said: ImportPicked, gathers: Bool) {
        if parts[title.id] != nil {
            let season: SeasonPick? = if case let .seasons(picks) = said { picks.first } else { nil }
            return relink(title, link, page, season)
        }
        guard owner == account else { return }
        placed = title
        let account = account
        let new: [(part: ImportPart, link: ImportLink)] = switch said {
        case .whole: []
        case let .seasons(picks): picks.map { (ImportPart(parent: title.id, season: $0.season, line: nil, name: page.nameRussian, toSeason: $0.toSeason, shift: $0.shift), link) }
        case let .run(picks): [(ImportPart(parent: title.id, season: ImportPart.all, line: nil, name: page.nameRussian, toSeason: picks.first?.toSeason, run: picks), link)]
        }
        Task {
            if gathers {
                guard await sync.gather(title.id, account: account) else { return sync.fail() }
            }
            if new.isEmpty { await sync.link(title.id, link, account: account) } else { await sync.split(new, account: account) }
        }
    }

    private func relink(_ title: ImportedTitle, _ link: ImportLink, _ page: MovieDetailed, _ season: SeasonPick?) {
        guard owner == account else { return }
        placed = title
        let account = account
        Task { await sync.relink(title.id, name: page.nameRussian, minutes: page.duration.map(Double.init), season, link, account: account) }
    }

    private func unlink(_ title: ImportedTitle) {
        guard parts[title.id] != nil else { return link(title, nil) }
        guard owner == account else { return }
        let account = account
        Task { await sync.join(title.id, account: account) }
    }

    private func lastInFile(_ title: ImportedTitle) -> EpisodePlace? {
        ImportSyncRule.last(episodes.filter { $0.title == title.id }.map { ($0.season, $0.episode) })
    }

    private func link(_ title: ImportedTitle, _ link: ImportLink?) {
        guard owner == account else { return }
        placed = title
        let account = account
        Task { await sync.link(title.id, link, account: account) }
    }

    /// Where the one just linked is now.
    @ViewBuilder
    private func placedNote(_ choice: ImportChoice) -> some View {
        if let placed {
            HStack(spacing: 10) {
                if let item = choice.items.first(where: { $0.id == placed.id }) {
                    Text(verbatim: "«\(placed.name)» теперь на вкладке «\(item.section.title)»")
                    if choice.section != item.section { button("Показать", isOff: false) { show(item.section) } }
                } else {
                    Text(verbatim: sync.isRunning ? "Сверяем «\(placed.name)» с сайтом…" : "«\(placed.name)» ещё не сверено с сайтом")
                }
                Spacer(minLength: 0)
                button("Скрыть", isOff: false) { self.placed = nil }
            }
            .font(KP.font(12.5, .medium))
            .foregroundStyle(KP.fg80)
        }
    }

    /// Nothing goes to the site: only «История» and «Итоги» here change.
    private func decide(_ choices: [DateChoice], _ pick: HistoryEdit.Pick) {
        guard owner == account else { return }
        Defaults[.historyEdits].merge(choices.map { ($0.key, $0.edit(pick, now: .now)) }) { _, new in new }
    }

    private func show(_ section: ImportChoice.Section) {
        guard choice?.sections.contains(section) == true else { return }
        choice?.section = section
        choice?.filter = .all
        choice?.query = ""
    }

    /// Its page, in the main window.
    private func open(_ item: ImportChoice.Item) { present(MovieSimple(movieId: item.path, name: item.name, poster: item.poster)) }

    private func present(_ movie: MovieSimple) {
        if let window = Windows.videolib.window { window.makeKeyAndOrderFront(nil) } else { openWindow(id: Windows.videolib.id) }
        appRouter.present(.title(movie))
    }

    private func close() { dismissWindow(id: Windows.importChoice.id) }

    private func update() {
        let base = ImportedHistory.choice(titles, episodes, here: ImportedHistory.here(viewings))
        let new = ImportChoice(base.items + ImportedHistory.items(days, edits, lateRules), chosen: base.chosen, sending: base.sending)
        if let choice {
            // Another account came in: the window is closing.
            guard owner == account else { return }
            self.choice = choice.updated(new)
            return
        }
        owner = account
        if let ticked = sync.ticked, ticked.account == account {
            choice = ImportChoice(new.items, chosen: ticked.ids, sending: new.sending)
        } else {
            choice = new
        }
    }

    // MARK: Its parts

    private var header: some View {
        let all = ImportedHistory.forSite(titles, episodes)
        let checked = all.count { !$0.sync.isEmpty }
        let series = all.count { $0.sync.isEmpty && $0.isSeries }
        let chosen = count(.agreed, .chosen)
        func count(_ states: ImportSync.State...) -> Int { all.count { title in states.contains { $0.rawValue == title.sync } } }
        let status = sync.status(added: ImportedHistory.addedCount(all), sent: ImportedHistory.sentCount(all), checked: checked, total: all.count, chosen: chosen, series: series, films: all.count - checked - series)
        let showsSent = !sync.isRunning && choice?.section != .sent && (choice?.count(.sent) ?? 0) > 0
        return VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: "Что добавить из файла")
                .font(KP.font(26, .heavy))
                .tracking(-0.5)
                .foregroundStyle(KP.fg)
            HStack(spacing: 12) {
                ImportStatus(text: status, size: 13.5, opens: showsSent) { show(.sent) }
                Spacer(minLength: 0)
                if sync.isRunning {
                    Button { sync.stop() } label: { Text(verbatim: "Остановить") }
                        .buttonStyle(KPSecondaryButtonStyle(size: 13))
                        .disabled(sync.isStopping)
                } else if chosen > 0 || checked < all.count {
                    ImportGoOnButton(title: chosen > 0 ? "Продолжить отправку" : "Продолжить сверку") { if chosen > 0 { sync.send() } else { sync.check() } }
                }
            }
            .frame(minHeight: 28)
            if sync.isRunning, checks, checked < all.count {
                ProgressView(value: Double(checked), total: Double(all.count))
                    .tint(KP.accent)
            }
        }
    }

    @ViewBuilder
    private func content(_ choice: ImportChoice) -> some View {
        let shown = choice.shown
        placedNote(choice)
        FlowLayout(spacing: 8) {
            ForEach(choice.sections) { item in
                KPPill(title: item.title, detail: choice.detail(item), selected: choice.section == item) {
                    self.choice?.section = item
                }
            }
        }
        if !choice.filters.isEmpty {
            FlowLayout(spacing: 8) {
                ForEach(choice.filters) { item in
                    let count = choice.count(item)
                    KPPill(title: item.title, detail: count > 0 ? count.grouped : nil, selected: choice.filter == item) { self.choice?.filter = item }
                }
            }
        }
        if !choice.items.isEmpty {
            Text(verbatim: ImportText.about(choice.section, hasSeries: choice.count(.series) > 0, hasFilms: choice.count(.films) > 0))
                .font(KP.font(13))
                .foregroundStyle(KP.fg55)
                .fixedSize(horizontal: false, vertical: true)
        }
        TextField(text: Binding { self.choice?.query ?? "" } set: { self.choice?.query = $0 }, prompt: Text(verbatim: "Найти по названию").foregroundStyle(KP.fg38)) {
            Text(verbatim: "Найти по названию")
        }
        .textFieldStyle(.plain)
        .font(KP.font(13))
        .foregroundStyle(KP.fg)
        .autocorrectionDisabled()
        .padding(.horizontal, 12)
        .frame(height: 32)
        .kpField()
        actions(choice, shown)
        ScrollView(.vertical) {
            LazyVStack(spacing: 6) {
                ForEach(choice.groups, id: \.title) { group in
                    if choice.filter == .all || choice.section == .sent || choice.section == .dates {
                        Text(verbatim: "\(group.title) · \(group.items.count.grouped)")
                            .font(KP.font(13, .semibold))
                            .foregroundStyle(KP.fg80)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(group.items) { item in row(item, isOn: choice.chosen.contains(item.id)) }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .overlay {
            if shown.isEmpty {
                Text(verbatim: choice.items.isEmpty ? "С сайтом ещё не сверено" : choice.count(choice.filter) == 0 ? "Таких здесь нет" : "Ничего не нашлось")
                    .font(KP.font(13))
                    .foregroundStyle(KP.fg55)
            }
        }
        bottom(choice)
    }

    @ViewBuilder
    private func actions(_ choice: ImportChoice, _ shown: [ImportChoice.Item]) -> some View {
        if ![.settled, .sent].contains(choice.section) || choice.items.contains(where: { $0.outcome == .refused && $0.section == choice.section }), !choice.items.isEmpty {
            HStack(spacing: 8) {
                if choice.section.isOffered {
                    button("Выбрать все", isOff: shown.allSatisfy { choice.chosen.contains($0.id) }) { self.choice?.setShown(true) }
                    button("Снять все", isOff: !shown.contains { choice.chosen.contains($0.id) }) { self.choice?.setShown(false) }
                }
                if choice.section == .dates {
                    let late = choice.shown.filter { $0.dateState == .open }.compactMap(\.late)
                    if !late.isEmpty { button("Поправить даты серий…", isOff: false) { lateQuestion = LateQuestion(open: late) } }
                    let isOff = choice.undecided.isEmpty
                    button(choice.undecided.contains(where: \.isHere) ? "Всем как сейчас" : "Всем с сайта", isOff: isOff) { (pickingAll, isPickingAll) = (.mine, true) }
                    button("Всем из файла", isOff: isOff) { (pickingAll, isPickingAll) = (.file, true) }
                }
                if choice.section == .behind {
                    button("Оставить как есть", isOff: choice.chosen(.behind) == 0) {
                        guard let ids = self.choice?.keepChosen() else { return }
                        let account = account
                        Task { await sync.keep(ids, account: account) }
                    }
                    .help("Больше не предлагать сдвинуть отмеченные")
                }
                if choice.section == .sent {
                    let refused = Set(choice.items.filter { $0.section == .sent && $0.outcome == .refused }.map(\.id))
                    if !refused.isEmpty {
                        ImportGoOnButton(title: "Сверить неотправленные ещё раз") {
                            let account = account
                            Task { await sync.retry(refused, account: account) }
                        }
                        .help("После сверки их можно выбрать снова")
                    }
                }
                if choice.section == .skipped || choice.section == .missing {
                    if shown.contains(where: { !$0.pairs.isEmpty }) { button("Связать сезоны у показанных…", isOff: false) { isPairingAll = true } }
                    ImportGoOnButton(title: "Сверить ещё раз") {
                        let account = account
                        let missing = choice.section == .missing
                        Task { await sync.retrySkipped(missing: missing, account: account) }
                    }
                    .help("Кроме тех, что вы сняли или оставили сами")
                }
            }
        }
    }

    private func button(_ title: String, isOff: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: title) }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
            .disabled(isOff)
            .opacity(isOff ? 0.45 : 1)
    }

    private func bottom(_ choice: ImportChoice) -> some View {
        // Where there's nothing to tick, only that something is ticked elsewhere.
        let isOffered = choice.section.isOffered
        // All that's ticked is on its way already.
        let isSending = sync.isRunning && sends && choice.chosen == choice.sending
        return HStack(spacing: 10) {
            if isOffered {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: ImportText.chosen(series: choice.chosenSeries, films: choice.chosenFilms, toSite: choice.chosenForSite, minutes: ImportPace.minutes(requests: ImportSyncRule.sendRequests(choice.chosenForSite))))
                        .font(KP.font(13, .semibold))
                        .foregroundStyle(KP.fg)
                    Text(verbatim: ImportText.effect(toSite: choice.chosenForSite))
                        .font(KP.font(12))
                        .foregroundStyle(KP.fg55)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !choice.chosen.isEmpty {
                Text(verbatim: "Выбрано на других вкладках: \(choice.chosen.count.grouped)")
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg55)
            }
            Spacer(minLength: 8)
            Button(action: close) { Text(verbatim: isOffered && !isSending ? "Не сейчас" : "Закрыть") }
                .buttonStyle(KPSheetButtonStyle(width: 110))
            if isOffered {
                Button {
                    let (ids, shown, account) = (choice.chosen, Set(choice.items.filter(\.section.isOffered).map(\.id)), account)
                    Task { await sync.choose(ids, of: shown, account: account) }
                } label: {
                    Text(verbatim: isSending && !choice.chosen.isEmpty ? "Отправляется…" : choice.chosen.isEmpty && !choice.sending.isEmpty ? "Отменить прежний выбор" : "Добавить выбранные")
                }
                .buttonStyle(KPSheetButtonStyle(primary: true, width: 240))
                .focusable(false)
                .disabled(isSending || (choice.chosen.isEmpty && choice.sending.isEmpty))
            }
        }
    }

    @ViewBuilder
    private func row(_ item: ImportChoice.Item, isOn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            plainRow(item, isOn: isOn)
            if let inFile = item.inFile, !inFile.summary.isEmpty {
                ImportCompared(item: item, inFile: inFile, isOpen: opened.contains(item.id), account: account) {
                    if opened.remove(item.id) == nil { opened.insert(item.id) }
                }
                .padding(.leading, 34)
            }
            if let part = item.part { note(part) }
            if let progress = item.progress { note(progress) }
            if let doubt = doubt(item) { note(doubt) }
            if !item.pairs.isEmpty { note("На сайте сезоны отдельно: " + item.pairs.joined(separator: "; ")) }
            if item.isLinked || !item.pairs.isEmpty || item.isApart || item.progress != nil || [.missing, .skipped].contains(item.section) { linkButtons(item) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface))
    }

    private func linkButtons(_ item: ImportChoice.Item) -> some View {
        let title = titles.first { $0.id == item.id }
        return FlowLayout(spacing: 8) {
            if !item.pairs.isEmpty, let title {
                button("Связать \(item.pairs.count.counted("сезон", "сезона", "сезонов"))", isOff: false) { split(title, pairs(title.id)) }
                    .help("Каждый сезон со своей карточкой. На сайт ничего не уйдёт")
            }
            if let start = item.beginning.flatMap({ id in titles.first { $0.id == id } }), let movie = start.movie {
                button("Это сезон «\(start.name)»?", isOff: title == nil) { (gathers, linkingTo, linking) = (false, movie, title) }
                    .help("Открыть эту карточку и выбрать сезон")
            }
            if item.isWhole {
                button("Связать по частям…", isOff: title == nil) { splitting = title }
                    .help("Сезоны и серии, у которых на сайте свои карточки")
            }
            if let series = item.series, let choice {
                let seasons = choice.seasons(of: series)
                if seasons.count > 1, item.section.isOffered, seasons.contains(where: { !choice.chosen.contains($0.id) }) {
                    button("Отметить все сезоны (\(seasons.count))", isOff: false) { for season in seasons { self.choice?.set(season.id, true) } }
                }
            }
            // All in one already: that's changed only as a whole.
            if parts[item.id]?.run == nil {
                button(item.isLinked ? "Изменить связь…" : "Найти на сайте…", isOff: title == nil) { (gathers, linkingTo, linking) = (false, nil, title) }
                    .help("Указать, какой это тайтл на сайте")
            }
            if let whole = item.series ?? (item.progress == nil ? nil : item.id), let parent = titles.first(where: { $0.id == whole }) {
                button("Связать весь сериал заново…", isOff: false) { (gathers, linkingTo, linking) = (true, title?.movie, parent) }
                    .help("Со всеми сезонами из файла, и с теми, что уже связаны")
            }
            if item.lacksEpisode, item.section == .skipped {
                button("Указать серию…", isOff: title == nil) { numbering = title }
                    .help("На сайте серии пронумерованы иначе")
            }
            if item.section == .skipped, !item.path.isEmpty {
                button("Добавить только в КиноЗал", isOff: false) {
                    let account = account
                    Task { await sync.addHere(item.id, account: account) }
                }
                .help("Записи появятся в «Истории», на сайт ничего не уйдёт")
            }
            // Without its page what was added couldn't be shown in «История».
            if item.isLinked, added[item.id] == nil, item.section != .sent, let title {
                button("Убрать связь", isOff: false) { unlink(title) }
                    .help(item.part == nil ? "КиноЗал поищет сам ещё раз" : "Серии вернутся к своему сериалу из файла")
            }
        }
        .padding(.leading, 34)
    }

    private func doubt(_ item: ImportChoice.Item) -> String? {
        guard item.isLinked, let title = titles.first(where: { $0.id == item.id }), let there = siteSeasons[title.titleId]?.seasons.map(\.number) else { return nil }
        if let part = parts[item.id] { return part.run == nil ? ImportPart.doubt(Int(part.season), linked: part.toSeason, there: there) : nil }
        guard let link = Defaults[.importLinks][item.id] else { return nil }
        return ImportPart.doubt(link.inFile.flatMap(ImportSync.place)?.season, linked: link.season, there: there)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(KP.font(12))
            .foregroundStyle(KP.fg55)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 34)
    }

    @ViewBuilder
    private func plainRow(_ item: ImportChoice.Item, isOn: Bool) -> some View {
        Group {
            if let dates = item.dates {
                datesRow(item, dates)
            } else if let late = item.late {
                lateRow(item, late)
            } else if item.section.isOffered {
                Toggle(isOn: Binding { isOn } set: { choice?.set(item.id, $0) }) { label(item) }
                    .toggleStyle(RowToggleStyle())
            } else if !item.path.isEmpty {
                HStack(spacing: 12) {
                    Button { open(item) } label: { label(item) }
                        .buttonStyle(.plain)
                        .help("Открыть страницу")
                    if item.isKept {
                        button("Вернуть", isOff: false) {
                            let account = account
                            Task { await sync.offer(item.id, account: account) }
                        }
                        .help("Снова предлагать сдвинуть на сайте")
                    }
                }
            } else {
                label(item)
                    .accessibilityElement(children: .combine)
            }
        }
    }

    private func lateRow(_ item: ImportChoice.Item, _ late: LateTitle.Asked) -> some View {
        func set(_ isAccepted: Bool?) {
            guard owner == account else { return }
            LateTitle.decide([late], isAccepted)
        }
        return VStack(alignment: .leading, spacing: 8) {
            Button { open(item) } label: { label(item) }
                .buttonStyle(.plain)
                .help("Открыть страницу")
            HStack(spacing: 8) {
                KPPill(title: "Как на сайте", detail: ReleaseDay.full(late.group.end), selected: late.group.isAccepted == true) { set(true) }
                KPPill(title: "Как в файле", selected: late.group.isAccepted == false) { set(false) }
                Spacer(minLength: 0)
                if late.group.isAccepted != nil {
                    button("Вернуть", isOff: false) { set(nil) }
                        .help("Снова не решено")
                }
            }
            .padding(.leading, 34)
        }
    }

    private func datesRow(_ item: ImportChoice.Item, _ dates: DateChoice) -> some View {
        let pick: HistoryEdit.Pick? = if case let .decided(pick) = item.dateState { pick } else { nil }
        func day(_ date: Date) -> String { ReleaseDay.full(date) }
        return VStack(alignment: .leading, spacing: 8) {
            Button { open(item) } label: { label(item) }
                .buttonStyle(.plain)
                .help("Открыть страницу")
            HStack(spacing: 8) {
                KPPill(title: dates.isHere ? "В КиноЗале" : "На сайте", detail: day(dates.mine), selected: pick == .mine) { decide([dates], .mine) }
                KPPill(title: "В файле", detail: day(dates.file), selected: pick == .file) { decide([dates], .file) }
                Spacer(minLength: 0)
                if item.dateState != .open {
                    if pick == nil {
                        Text(verbatim: "Своя дата")
                            .font(KP.font(12))
                            .foregroundStyle(KP.fg55)
                    }
                    button("Вернуть", isOff: false) { Defaults[.historyEdits][dates.key] = nil }
                        .help("Снова не решено")
                }
            }
            .padding(.leading, 34)
        }
    }

    private func label(_ item: ImportChoice.Item) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.isSeries ? "tv" : "film")
                .foregroundStyle(KP.fg38)
                .frame(width: 22)
                .accessibilityLabel(Text(verbatim: item.isSeries ? "Сериал" : "Фильм"))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.name)
                    .font(KP.font(13.5, .semibold))
                    .foregroundStyle(KP.fg)
                Text(verbatim: item.detail)
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg55)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: item.status)
                .font(KP.font(12))
                .foregroundStyle(KP.fg38)
        }
        .lineLimit(1)
        .contentShape(Rectangle())
    }
}

/// How far it is. `opens`: a press shows more.
struct ImportStatus: View {
    let text: String
    let size: CGFloat
    let opens: Bool
    var hint = "Показать добавленное"
    let action: () -> Void

    var body: some View {
        if opens {
            Button(action: action) {
                HStack(spacing: 5) {
                    label
                    Image(systemName: "chevron.right").font(.system(size: size - 3, weight: .semibold)).foregroundStyle(KP.fg55)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(hint)
        } else {
            label
        }
    }

    private var label: some View {
        Text(verbatim: text)
            .font(KP.font(size, .medium))
            .foregroundStyle(KP.fg55)
            .lineLimit(2)
    }
}

/// The system's empty checkbox is hardly seen on a dark row.
struct RowToggleStyle: ToggleStyle {
    func makeBody(configuration: ToggleStyleConfiguration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(configuration.isOn ? KP.accent : .clear)
                    .strokeBorder(configuration.isOn ? KP.accent : KP.fg55, lineWidth: 1.5)
                    .overlay {
                        if configuration.isOn {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 18, height: 18)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(Text(verbatim: configuration.isOn ? "отмечено" : "не отмечено"))
    }
}
