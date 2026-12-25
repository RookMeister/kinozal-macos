import Defaults
import SwiftUI

/// «Связать по частям…»: a series of the file whose seasons have cards of their own on the site, or whose episodes are
/// films there. Each part is told apart by hand; what isn't stays with the series. Nothing is sent.
struct ImportPartsSheet: View {
    typealias Pair = (part: ImportPart, link: ImportLink)

    let title: ImportedTitle
    /// What's left of it: the parts that are linked already are titles of their own.
    let lines: [ImportedEpisode]
    /// As the site calls it, when it's in its list.
    let siteName: String?
    /// What other titles of the file have of a page.
    let taken: (String) -> [(name: String, places: Set<EpisodePlace>)]
    let open: (MovieSimple) -> Void
    let done: ([Pair]) -> Void

    @Environment(\.dismiss) private var dismiss
    /// By the part's id.
    @State private var pairs: [String: Pair] = [:]
    @State private var opened: Set<String> = []
    @State private var finding: ImportedTitle?
    @State private var note: String?
    @State private var isSearching = false

    init(title: ImportedTitle, lines: [ImportedEpisode], cards: [SeasonCard], siteName: String?, taken: @escaping (String) -> [(name: String, places: Set<EpisodePlace>)], open: @escaping (MovieSimple) -> Void, done: @escaping ([Pair]) -> Void) {
        (self.title, self.lines, self.siteName, self.taken, self.open, self.done) = (title, lines, siteName, taken, open, done)
        _pairs = State(initialValue: Self.byId(ImportSync.pairs(title, lines, cards)))
    }

    private static func byId(_ pairs: [Pair]) -> [String: Pair] { Dictionary(pairs.map { ($0.part.id, $0) }) { first, _ in first } }

    private var seasons: [String] { Set(lines.map(\.season)).sorted { (Int($0) ?? 0, $0) < (Int($1) ?? 0, $1) } }

    var body: some View {
        KPSheet(title: "Связать по частям", subtitle: title.name, symbol: "square.split.2x1", width: 660, height: 660) {
            text("Укажите карточку сайта для каждого сезона. Если серия на сайте вышла отдельным фильмом, раскройте сезон и свяжите её. Остальное останется с сериалом.")
            HStack(spacing: 10) {
                Button(action: search) { Text(verbatim: isSearching ? "Ищем…" : "Подобрать по [ТВ-1], [ТВ-2]…") }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    .disabled(isSearching)
                if let note { text(note) }
            }
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(seasons, id: \.self) { season($0) }
                }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 10) {
                text(pairs.isEmpty ? "Пока ничего не выбрано" : "На сайт ничего не уйдёт: сначала части сверятся.")
                Spacer()
                Button {
                    done(Array(pairs.values))
                    dismiss()
                } label: { Text(verbatim: pairs.isEmpty ? "Связать" : "Связать: \(pairs.count)") }
                    .buttonStyle(KPSheetButtonStyle(primary: true, width: 150))
                    .disabled(pairs.isEmpty)
            }
        }
        .sheet(item: $finding) { part in
            ImportLinkSheet(title: part, inFile: ImportedHistory.inFile(part, own(part)), isAdded: false, seasons: part.isSeries ? ImportSync.seasons(own(part)) : [], taken: { takenHere($0, except: part.id) }, open: open) { link, page, said in
                guard var new = made(part.id) else { return }
                let seasons: [SeasonPick]? = if case let .seasons(picks) = said { picks } else { nil }
                new = ImportPart(parent: new.parent, season: new.season, line: new.line, name: page.nameRussian, minutes: new.isFilm ? page.duration.map(Double.init) : nil,
                                 toSeason: seasons?.first?.toSeason, shift: seasons?.first?.shift ?? 0)
                pairs[part.id] = (new, link)
            }
        }
    }

    // MARK: Parts

    private func part(_ season: String, _ line: ImportedEpisode? = nil) -> ImportPart { ImportPart(parent: title.id, season: season, line: line?.id, name: title.name) }

    private func made(_ id: String) -> ImportPart? {
        lines.lazy.flatMap { [part($0.season), part($0.season, $0)] }.first { $0.id == id }
    }

    /// As a title of its own, to look for it.
    private func asTitle(_ part: ImportPart, _ line: ImportedEpisode?) -> ImportedTitle {
        ImportedTitle(
            id: part.id, isSeries: !part.isFilm, name: line.map { $0.name.isEmpty ? title.name : $0.name } ?? title.name, status: title.status, rating: nil, minutes: title.minutes,
            left: nil, day: line?.day ?? "", titleId: "", path: "", poster: "", sync: "", sitePlace: "", keptPlace: ""
        )
    }

    private func own(_ part: ImportedTitle) -> [ImportedEpisode] { made(part.id).map { made in lines.filter { $0.season == made.season } } ?? [] }

    /// Also what's picked here and isn't linked yet.
    private func takenHere(_ page: String, except id: String) -> [(name: String, places: Set<EpisodePlace>)] {
        taken(page) + pairs.values.filter { $0.part.id != id && $0.link.titleId == page && !$0.part.isFilm }.compactMap { pair in
            guard pair.part.toSeason != nil else { return nil }
            return ("\(pair.part.season) сезон", Set(lines.filter { $0.season == pair.part.season }.compactMap { line in
                let there = pair.part.onSite(line.season, line.episode)
                return EpisodePlace(season: there.season, episode: there.episode)
            }))
        }
    }

    private func search() {
        (isSearching, note) = (true, nil)
        Task {
            defer { isSearching = false }
            do {
                let found = ImportSync.pairs(title, lines, try await ImportGate.byHand(isPressed: true) { try await ImportSync.shared.findCards(title, name: siteName) })
                // What was picked by hand stays.
                pairs.merge(Self.byId(found)) { mine, _ in mine }
                note = found.isEmpty ? "Карточек сезонов не нашлось, свяжите через поиск." : "Нашлось: \(found.count.counted("сезон", "сезона", "сезонов")). Проверьте пары."
            } catch { note = ImportGate.why(error) ?? "Сайт не ответил, попробуйте ещё раз." }
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func season(_ season: String) -> some View {
        let own = lines.filter { $0.season == season }.sorted { (Int($0.episode) ?? .max, $0.name) < (Int($1.episode) ?? .max, $1.name) }
        let whole = part(season)
        let numbers = Set(own.compactMap { Int($0.episode) })
        VStack(alignment: .leading, spacing: 8) {
            if numbers.isEmpty {
                strong("\(season) сезон: \(own.count.counted("спецвыпуск", "спецвыпуска", "спецвыпусков"))")
            } else {
                line(whole, name: SiteSeasons.Season(Int(season) ?? 0, numbers).text, count: numbers.count, as: asTitle(whole, nil))
            }
            Button { if opened.remove(season) == nil { opened.insert(season) } } label: {
                HStack(spacing: 5) {
                    Text(verbatim: opened.contains(season) ? "Свернуть серии" : "Отдельные серии")
                    Image(systemName: opened.contains(season) ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .font(KP.font(12, .medium))
                .foregroundStyle(KP.fg55)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A linked one stays in sight.
            ForEach(own.filter { opened.contains(season) || pairs[part(season, $0).id] != nil }) { episode in
                let single = part(season, episode)
                line(single, name: [episode.episode.isEmpty ? "Спецвыпуск" : "\(episode.episode) серия", episode.name.isEmpty ? nil : "«\(episode.name)»", MyShowsFile.date(episode.day).map { ReleaseDay.full($0) }].compactMap { $0 }.joined(separator: " · "),
                     count: nil, as: asTitle(single, episode))
                    .padding(.leading, 16)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface))
    }

    /// `count`: the file's episodes in a season; nil for a film.
    private func line(_ part: ImportPart, name: String, count: Int?, as title: ImportedTitle) -> some View {
        HStack(spacing: 12) {
            if let pair = pairs[part.id] {
                HistoryPoster(url: pair.link.poster, isSeries: count != nil)
                    .frame(width: 34, height: 51)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                strong(name)
                if let pair = pairs[part.id] { text("→ \(pair.part.name)" + (pair.part.toSeason.map { ", \($0) сезон" } ?? "")) }
                if let there = mismatch(part.id, count) { text(there) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if pairs[part.id] != nil {
                Button { pairs[part.id] = nil } label: { Text(verbatim: "Убрать") }
                    .buttonStyle(KPSecondaryButtonStyle(size: 12.5))
            }
            Button { finding = title } label: { Text(verbatim: pairs[part.id] != nil ? "Другая…" : count == nil ? "Найти фильм…" : "Найти на сайте…") }
                .buttonStyle(KPSecondaryButtonStyle(size: 12.5))
        }
    }

    /// What the card has, once it was read; the numbers are settled by the check.
    private func mismatch(_ id: String, _ count: Int?) -> String? {
        guard let count, let pair = pairs[id], let there = onSite[pair.link.titleId] else { return nil }
        let total = there.seasons.reduce(0) { $0 + $1.count }
        return "\(there.title): \(there.summary)" + (total == count ? "" : ", а в файле \(count). Если не сойдётся, после сверки укажите серию.")
    }

    @Default(.siteSeasons) private var onSite

    private func strong(_ text: String) -> some View {
        Text(verbatim: text)
            .font(KP.font(13, .medium))
            .foregroundStyle(KP.fg)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ text: String) -> some View {
        Text(verbatim: text)
            .font(KP.font(12.5))
            .foregroundStyle(KP.fg55)
            .fixedSize(horizontal: false, vertical: true)
    }
}
