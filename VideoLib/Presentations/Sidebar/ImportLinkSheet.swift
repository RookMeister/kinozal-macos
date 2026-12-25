import Dependencies
import SwiftUI

/// What was said of a page.
enum ImportPicked {
    /// The title is the page, with the same numbers.
    case whole
    /// These seasons are others there.
    case seasons([SeasonPick])
    /// All the seasons one after another.
    case run([SeasonPick])
}

/// «Найти на сайте…»: which page of the site an imported title is. It's searched as the person types and presses return,
/// and the page is looked at before it's taken. Nothing is sent.
struct ImportLinkSheet: View {
    let title: ImportedTitle
    let inFile: InFile
    /// It's in «История» already.
    let isAdded: Bool
    /// The file's seasons; empty for a film.
    let seasons: [SeasonPick.Season]
    /// What other titles of the file have of a page.
    let taken: (String) -> [(name: String, places: Set<EpisodePlace>)]
    /// The page to begin with, instead of a search.
    var start: MovieSimple?
    let open: (MovieSimple) -> Void
    /// «Связать по частям…»; nil: it is a part.
    var split: (() -> Void)?
    let pick: (ImportLink, MovieDetailed, ImportPicked) -> Void

    @Environment(\.dismiss) private var dismiss
    @Dependency(\.searchRepository) private var searchRepository
    @Dependency(\.getMovieDetailsUseCase) private var getDetails
    @State private var query: String
    @State private var results: [MovieSimple] = []
    @State private var page: MovieDetailed?
    /// What the page has, read before it's taken.
    @State private var voices = VoiceLook()
    /// By the file's season: which it is there.
    @State private var picked: [String: Int] = [:]
    @State private var isRun = false
    /// The one whose page is being read.
    @State private var reading: MovieSimple.ID?
    @State private var note: String?
    @State private var isSearching = false
    @State private var work: Task<Void, Never>?

    init(title: ImportedTitle, inFile: InFile, isAdded: Bool, seasons: [SeasonPick.Season], taken: @escaping (String) -> [(name: String, places: Set<EpisodePlace>)], start: MovieSimple? = nil, open: @escaping (MovieSimple) -> Void, split: (() -> Void)? = nil, pick: @escaping (ImportLink, MovieDetailed, ImportPicked) -> Void) {
        self.split = split
        (self.title, self.inFile, self.isAdded, self.seasons, self.taken, self.start, self.open, self.pick) = (title, inFile, isAdded, seasons, taken, start, open, pick)
        _query = State(initialValue: MyShowsFile.Name(title.name).base)
    }

    var body: some View {
        KPSheet(title: "Что это на сайте", subtitle: title.name, symbol: "magnifyingglass", width: 600, height: 700) {
            SeasonsView(title: "В файле", summary: inFile.summary, seasons: inFile.seasons)
            if page != nil, let closed = ImportGate.closedText { text(closed + ".") }
            if let page { chosen(page) } else { list }
        }
        .onAppear { if let start { read(start, isPressed: false) } else { find(isPressed: false) } }
        .onDisappear { work?.cancel(); voices.stop() }
        .onChange(of: voices.places) { suggest() }
        .onChange(of: voices.isLooking) { suggest() }
    }

    private var places: [EpisodePlace] { voices.places }
    private var wanted: SiteVoices.Need { .places(Set(seasons.flatMap { own in own.episodes.compactMap { EpisodePlace(season: own.season, episode: "\($0)") } })) }

    // MARK: Search

    @ViewBuilder
    private var list: some View {
        HStack(spacing: 8) {
            TextField(text: $query, prompt: Text(verbatim: "Название на сайте").foregroundStyle(KP.fg38)) {
                Text(verbatim: "Название на сайте")
            }
            .textFieldStyle(.plain)
            .font(KP.font(13))
            .foregroundStyle(KP.fg)
            .autocorrectionDisabled()
            .onSubmit { find() }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .kpField()
            Button { find() } label: { Text(verbatim: "Найти") }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
        }
        if let note { text(note) }
        ScrollView(.vertical) {
            LazyVStack(spacing: 6) {
                ForEach(results) { row($0) }
            }
        }
        .frame(maxHeight: .infinity)
        .overlay { if isSearching { ProgressView().controlSize(.small) } }
    }

    private func row(_ movie: MovieSimple) -> some View {
        Button { read(movie) } label: {
            HStack(spacing: 12) {
                poster(movie.poster ?? "")
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: movie.name ?? "Без названия")
                        .font(KP.font(13.5, .semibold))
                        .foregroundStyle(KP.fg)
                    Text(verbatim: [movie.cat?.title, movie.details].compactMap { $0 }.joined(separator: " · "))
                        .font(KP.font(12))
                        .foregroundStyle(KP.fg55)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if reading == movie.id { ProgressView().controlSize(.small) }
            }
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface))
    }

    /// `isPressed`: not what the sheet begins with by itself.
    private func find(isPressed: Bool = true) {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return }
        work?.cancel()
        (note, results, isSearching, reading) = (nil, [], true, nil)
        work = Task {
            do {
                let found = try await ImportGate.byHand(isPressed: isPressed) { try await searchRepository.search(query: query, page: 1) }.filter { $0.movieId.id != nil }
                guard !Task.isCancelled else { return }
                (results, note) = (found, found.isEmpty ? "Ничего не нашлось. Попробуйте русское название или часть названия." : nil)
            } catch {
                guard !Task.isCancelled else { return }
                note = ImportGate.why(error) ?? "Сайт не ответил, попробуйте ещё раз."
            }
            isSearching = false
        }
    }

    private func read(_ movie: MovieSimple, isPressed: Bool = true) {
        work?.cancel()
        (note, reading, isSearching) = (nil, movie.id, false)
        work = Task {
            do {
                let details = try await ImportGate.byHand(isPressed: isPressed) { try await getDetails(movieId: movie.movieId) }
                guard !Task.isCancelled else { return }
                voices.clear()
                (page, reading, picked) = (details, nil, [:])
                isRun = false
                guard details.series != nil else { return }
                voices.start(details, for: wanted)
            } catch {
                guard !Task.isCancelled else { return }
                (note, reading) = (ImportGate.why(error) ?? "Не удалось открыть страницу, попробуйте ещё раз.", nil)
            }
        }
    }

    /// The season of the same number at once; another one only when all the voice-overs were looked through. What was picked
    /// by hand stays.
    private func suggest() {
        guard let page, !places.isEmpty else { return }
        let others = taken(page.movieId.id ?? "").reduce(into: Set<EpisodePlace>()) { $0.formUnion($1.places) }
        for own in seasons where picked[own.season] == nil {
            guard let season = SeasonPick.initial(own, on: places, taken: others), season == Int(own.season) || voices.isWhole else { continue }
            picked[own.season] = season
        }
    }

    // MARK: The page

    @ViewBuilder
    private func chosen(_ page: MovieDetailed) -> some View {
        let isSameKind = (page.series != nil) == title.isSeries
        let others = taken(page.movieId.id ?? "")
        let own = seasons.reduce(into: Set<EpisodePlace>()) { all, own in
            if isRun, let run, let pick = run.first(where: { $0.season == own.season }) {
                all.formUnion(own.episodes.map { EpisodePlace(season: pick.toSeason, episode: $0 - pick.shift) })
            } else if let season = picked[own.season] { all.formUnion(SeasonPick.places(own.episodes, in: season, on: places)) }
        }
        let shared = others.filter { !$0.places.isDisjoint(with: own) }.map(\.name)
        // Which season it is has to be said, once the seasons are known.
        let isReady = isSameKind && !(voices.isLooking && picked.count < seasons.count) && (seasons.isEmpty || places.isEmpty || isRun || !picked.isEmpty)
        // Many seasons take more than the sheet is high; the buttons stay in sight.
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    HistoryPoster(url: page.poster, isSeries: page.series != nil)
                        .frame(width: 120, height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: page.nameRussian)
                            .font(KP.font(17, .bold))
                            .foregroundStyle(KP.fg)
                        if let original = page.nameOriginal { text(original) }
                        text([page.series != nil ? "Сериал" : "Фильм", page.year, page.duration.map { "\($0) мин" }].compactMap { $0 }.joined(separator: " · "))
                        Button { open(MovieSimple(movieId: page.movieId, name: page.nameRussian, poster: page.poster)) } label: { Text(verbatim: "Открыть страницу") }
                            .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if page.series != nil {
                    if !places.isEmpty {
                        let onSite = SiteSeasons(places, isWhole: voices.isWhole)
                        SeasonsView(title: onSite.title, summary: onSite.summary, seasons: onSite.text)
                    }
                    VoiceLookNote(voices: voices) { voices.goOn(for: wanted) }
                    if !voices.isWhole, let planned { text(planned) }
                }
                if !isSameKind {
                    if title.isSeries, let split {
                        text("На сайте это фильм. Если это одна из серий файла, свяжите сериал по частям.")
                        Button { dismiss(); split() } label: { Text(verbatim: "Связать по частям…") }
                            .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    }
                    text(title.isSeries ? "В файле это сериал, а на сайте фильм: целиком связать их нельзя." : "В файле это фильм, а на сайте сериал: связать их нельзя.")
                } else if !seasons.isEmpty, !places.isEmpty {
                    if let run { runChoice(run) }
                    if !isRun { whichSeasons(others.reduce(into: Set<EpisodePlace>()) { $0.formUnion($1.places) }) }
                }
                if isSameKind, !shared.isEmpty {
                    text("Эти серии уже есть у другого тайтла из файла: \(shared.map { "«\($0)»" }.joined(separator: ", ")). Одинаковые серии посчитаются один раз.")
                }
                if isAdded { text("Записи в «Истории» перейдут на эту страницу. То, что уже отправлено на сайт, там останется.") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        HStack(spacing: 10) {
            Button { work?.cancel(); voices.clear(); self.page = nil } label: { Text(verbatim: "Назад к поиску") }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
            Spacer()
            Button {
                guard let id = page.movieId.id else { return }
                pick(ImportLink(titleId: id, path: page.movieId, poster: page.poster), page, result)
                dismiss()
            } label: { Text(verbatim: "Это он") }
                .buttonStyle(KPSheetButtonStyle(primary: true, width: 150))
                .disabled(!isReady)
                .opacity(isReady ? 1 : 0.45)
        }
    }

    private var run: [SeasonPick]? { split == nil || !voices.isWhole ? nil : SeasonPick.run(seasons, on: places) }

    /// The page's own schedule: that a season came out is no promise of its episodes, so it's only told.
    private var planned: String? {
        let out = SiteSeasons.out((page?.schedule ?? []).flatMap(\.items).map { ($0.title, $0.releaseDate) }, now: .now).subtracting(places.map(\.season))
        return out.isEmpty ? nil : "По графику на странице вышли и другие сезоны: \(InFile.ranges(out.sorted()))."
    }

    private var result: ImportPicked {
        if isRun, let run { return .run(run) }
        return places.isEmpty || picked.isEmpty ? .whole : made.map { .seasons($0) } ?? .whole
    }

    /// «Серии подряд»: which are which is shown before it's taken.
    @ViewBuilder
    private func runChoice(_ run: [SeasonPick]) -> some View {
        let count = seasons.filter { own in run.contains { $0.season == own.season } }.reduce(0) { $0 + $1.episodes.count }
        VStack(alignment: .leading, spacing: 6) {
            text("На сайте один сезон, а в файле \(run.count.counted("сезон", "сезона", "сезонов")). Серии могут идти подряд.")
            KPPill(title: "Серии подряд, все сезоны сразу", selected: isRun) { isRun.toggle() }
            if isRun {
                ScrollView(.vertical) {
                    Text(verbatim: run.compactMap { pick in
                        guard let own = seasons.first(where: { $0.season == pick.season }), let first = own.episodes.first, let last = own.episodes.last else { return nil }
                        return "\(pick.season) сезон, серии \(first)–\(last) → на сайте \(first - pick.shift)–\(last - pick.shift)"
                    }.joined(separator: "\n"))
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg80)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(110, CGFloat(run.count) * 17))
                text(count == places.count ? "Число серий совпадает: \(count)." : "В файле \(count.counted("серия", "серии", "серий")), на сайте \(places.count). Если какой-то сезон досмотрен не до конца, следующие сдвинутся: проверьте соответствие.")
                text("Спецвыпуски без номера счёт не сдвигают.")
            }
        }
    }

    /// A part always says its season; a whole title only when the numbers differ.
    private var made: [SeasonPick]? {
        let made = SeasonPick.made(picked, seasons, on: places)
        guard made == nil, split == nil else { return made }
        return seasons.compactMap { own in picked[own.season].map { SeasonPick(season: own.season, toSeason: $0, shift: SeasonPick.shift(own.episodes, in: $0, on: places) ?? 0) } }
    }

    /// «Какой это сезон на сайте?»: answered already when the numbers are the same.
    @ViewBuilder
    private func whichSeasons(_ taken: Set<EpisodePlace>) -> some View {
        let there = Dictionary(grouping: places, by: \.season).mapValues { Set($0).count }
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(seasons, id: \.season) { own in
                    let likely = voices.isWhole ? SeasonPick.likely(own, on: places, taken: taken) : nil
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "Какой это сезон на сайте? В файле \(own.season) сезон, \(own.episodes.count.counted("серия", "серии", "серий"))")
                            .font(KP.font(12.5, .medium))
                            .foregroundStyle(KP.fg)
                        FlowLayout(spacing: 8) {
                            ForEach(there.keys.sorted(), id: \.self) { season in
                                let isTaken = !taken.isDisjoint(with: SeasonPick.places(own.episodes, in: season, on: places))
                                KPPill(title: "\(season) сезон", detail: [
                                    (there[season] ?? 0).counted("серия", "серии", "серий"), isTaken ? "уже связан" : nil, picked[own.season] == nil && likely == season ? "похоже, этот" : nil,
                                ].compactMap { $0 }.joined(separator: " · "), selected: picked[own.season] == season) {
                                    picked[own.season] = picked[own.season] == season ? nil : season
                                }
                            }
                        }
                        if let season = picked[own.season], SeasonPick.shift(own.episodes, in: season, on: places) == nil {
                            text("Номера серий не сходятся. После сверки нажмите «Указать серию…».")
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: min(150, CGFloat(seasons.count) * 78))
    }

    private func poster(_ url: String) -> some View {
        HistoryPoster(url: url, isSeries: title.isSeries)
            .frame(width: 40, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func text(_ text: String) -> some View {
        Text(verbatim: text)
            .font(KP.font(12.5))
            .foregroundStyle(KP.fg55)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// «Указать серию…»: the site has its episodes numbered otherwise.
struct ImportEpisodeSheet: View {
    let title: ImportedTitle
    /// The file's, those with a number.
    let places: [EpisodePlace]
    let inFile: InFile
    let last: EpisodePlace?
    /// A season of the file with a page of its own: numbered as there.
    var isPart = false
    let pick: (EpisodePlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var voices = VoiceLook()
    @State private var season: String?
    /// As far from the beginning as the file's last: only marked, not chosen.
    @State private var likely: EpisodePlace?

    private var seasons: [MovieSeason] { SiteLook.seasons(voices.places) }

    private var question: String {
        let place = last.map { ": \($0.season) сезон, \($0.episode) серия" } ?? ""
        return "Последней серии из файла на сайте нет\(place). Выберите, какая из серий сайта последняя, которую вы посмотрели. " + (isPart ? "Остальные серии этого сезона КиноЗал пронумерует по порядку от неё." : "В «Истории» номера останутся как в файле.")
    }

    var body: some View {
        KPSheet(title: "Последняя просмотренная серия", subtitle: title.name, symbol: "list.number", width: 560, height: 580) {
            SeasonsView(title: "В файле", summary: inFile.summary, seasons: inFile.seasons)
            Text(verbatim: question)
                .font(KP.font(12.5))
                .foregroundStyle(KP.fg55)
                .fixedSize(horizontal: false, vertical: true)
            VoiceLookNote(voices: voices, retry: { start(isPressed: true) }) { voices.goOn(at: title.path, for: .all) }
            if let likely {
                Text(verbatim: "По порядку подходит \(likely.season) сезон, \(likely.episode) серия: до неё на сайте столько же серий, сколько в файле.")
                    .font(KP.font(12.5, .medium))
                    .foregroundStyle(KP.fg80)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    FlowLayout(spacing: 8) {
                        ForEach(seasons) { item in
                            KPPill(title: item.name, selected: season == item.seasonId) { season = item.seasonId }
                        }
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(seasons.first { $0.seasonId == season }?.episodes ?? []) { episode in
                            KPPill(title: episode.name, detail: likely != nil && EpisodePlace(season: season ?? "", episode: episode.episodeId) == likely ? "похоже, эта" : nil) {
                                guard let season, let place = EpisodePlace(season: season, episode: episode.episodeId) else { return }
                                pick(place)
                                dismiss()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        }
        .onAppear { start(isPressed: false) }
        .onDisappear { voices.stop() }
        .onChange(of: voices.isLooking) {
            guard !voices.isLooking, !voices.places.isEmpty else { return }
            likely = voices.isWhole ? InFile.sameByOrder(isPart ? places.map { EpisodePlace(season: 1, episode: $0.episode) } : places, on: voices.places) : nil
            if season == nil { season = seasons.first { Int($0.seasonId) == likely?.season }?.seasonId ?? seasons.last?.seasonId }
        }
    }

    /// Numbered otherwise there, so all there is has to be seen.
    private func start(isPressed: Bool) { voices.start(at: title.path, for: .all, isPressed: isPressed) }
}

/// How far the voice-overs are looked through, «Проверить остальные» and «Остановить».
struct VoiceLookNote: View {
    let voices: VoiceLook
    var retry: (() -> Void)?
    let goOn: () -> Void

    var body: some View {
        if voices.isLooking {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                text(voices.progress)
                if voices.total > 1 { button("Остановить") { voices.stop() } }
            }
        } else {
            if let problem = voices.problem {
                HStack(spacing: 10) {
                    text(problem)
                    if let retry, voices.places.isEmpty { button("Ещё раз", retry) }
                }
            }
            if let seen = voices.seen {
                HStack(spacing: 10) {
                    text(seen)
                    if let further = voices.further { button(further, goOn).help("Не больше пяти за раз, чтобы не перегружать сайт") }
                }
            }
        }
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: title) }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
    }

    private func text(_ text: String) -> some View {
        Text(verbatim: text)
            .font(KP.font(12.5))
            .foregroundStyle(KP.fg55)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The seasons and the episodes of the file or of the site: to compare them.
struct SeasonsView: View {
    let title: String
    let summary: String
    let seasons: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(title): \(summary)")
                .font(KP.font(12.5, .medium))
                .foregroundStyle(KP.fg80)
                .fixedSize(horizontal: false, vertical: true)
            if !seasons.isEmpty {
                ScrollView(.vertical) {
                    Text(verbatim: seasons)
                        .font(KP.font(12))
                        .foregroundStyle(KP.fg55)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Many seasons are scrolled through: the search needs the room.
                .frame(height: min(80, CGFloat(seasons.split(separator: "\n").count) * 17))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface))
    }
}

/// In a row of the window: what the file has and what the site has, in short, and side by side once opened.
struct ImportCompared: View {
    let item: ImportChoice.Item
    let inFile: InFile
    let isOpen: Bool
    let account: String?
    let toggle: () -> Void

    @State private var voices = VoiceLook()

    /// The page is known, its seasons aren't: they're asked for once, when the row is opened.
    private var isUnknown: Bool { item.isSeries && !item.path.isEmpty && item.onSite == nil }
    /// Not all the voice-overs were looked through.
    private var hasMore: Bool { item.isSeries && !item.path.isEmpty && item.onSite?.isWhole != true && (item.onSite != nil || item.lacksEpisode) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            line("В файле: \(inFile.summary)", KP.fg80)
            if let onSite = item.onSite { line("\(onSite.title): \(onSite.summary)", KP.fg80) }
            if !inFile.seasons.isEmpty {
                Button(action: toggle) {
                    HStack(spacing: 5) {
                        Text(verbatim: isOpen ? "Свернуть" : "По сезонам")
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .font(KP.font(12, .medium))
                    .foregroundStyle(KP.fg55)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if isOpen {
                    HStack(alignment: .top, spacing: 24) {
                        column("В файле", inFile.seasons)
                        if !item.path.isEmpty { column(item.onSite?.title ?? "На сайте", item.onSite?.text ?? voices.problem ?? (voices.isLooking ? "Загружаем…" : "Неизвестно")) }
                    }
                    .onAppear { if isUnknown, !voices.isLooking { voices.start(at: item.path, for: .places([])) } }
                }
            }
            if voices.isLooking || voices.total > 1 || voices.problem != nil {
                VoiceLookNote(voices: voices, goOn: goOn)
            } else if hasMore {
                Button(action: goOn) { Text(verbatim: "Проверить остальные") }
                    .buttonStyle(KPSecondaryButtonStyle(size: 12.5))
                    .help("Посмотреть серии в других озвучках, не больше пяти за раз")
            }
        }
        .onDisappear { voices.stop() }
        // The episode is there after all, or in none of them.
        .onChange(of: voices.isLooking) {
            guard !voices.isLooking, voices.isSettled, item.lacksEpisode, voices.count > 1 else { return }
            Task { await ImportSync.shared.askAgain(item.id, account: account) }
        }
    }

    /// What comes is kept, and the row gets it from there.
    private func goOn() {
        Task { voices.goOn(at: item.path, for: item.lacksEpisode ? await ImportSync.shared.need(item.id) : .all) }
    }

    private func column(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            line(title, KP.fg80)
            line(text, KP.fg55)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(verbatim: text)
            .font(KP.font(12))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
