import Foundation

/// What to do with an imported title. First the site is only asked what it has; then what it lacks and what it's behind in
/// is shown to choose from, and only the chosen goes there. Free of the rest of the app, so `scripts/tests` can check it.
enum ImportSyncRule {
    /// `ImportedTitle.sync`.
    enum State: String, CaseIterable, Sendable {
        /// The site hasn't been asked about it.
        case waiting = ""
        /// The site doesn't have it.
        case add
        /// Chosen of those, and not sent yet.
        case agreed
        /// The site is behind.
        case behind
        /// Chosen of those, and not sent yet.
        case chosen
        case sent
        /// The site has it already.
        case left
        /// It was decided otherwise by hand: a mark taken off, «Оставить как есть».
        case declined
        case missing
        case unsure
        /// The site's list has another title of this very name: another version of it, maybe.
        case namesake
        case noEpisode
        /// Only in voice-overs this account can't watch: the site can't be told of it.
        case premium
        case refused
        /// Its page couldn't be made out: the others go on without it.
        case unread
        /// The site didn't give its episodes.
        case listless

        /// Worth another try, `missing` ones apart.
        static let skipped: [State] = [.unsure, .namesake, .noEpisode, .premium, .refused, .unread, .listless]

        var reason: String {
            switch self {
            case .waiting, .add, .agreed, .behind, .chosen, .sent, .left: ""
            case .declined: "отметка снята вами или оставлено как есть"
            case .missing: "не нашлось на сайте"
            case .unsure: "на сайте несколько похожих или другая длительность"
            case .namesake: "в вашей истории на сайте уже есть тайтл с таким названием"
            case .noEpisode: "на сайте нет такой серии"
            case .premium: "серия есть только в озвучках Premium"
            case .refused: "сайт не принял отметку"
            case .unread: "не удалось прочитать страницу"
            case .listless: "сайт не отдал список серий"
            }
        }

        var isPicked: Bool { self == .agreed || self == .chosen }

        /// It's its turn: to be asked about (`checks`), or, chosen by name, to be sent (`sends`). Nothing else ever goes.
        static func goes(_ sync: String, checks: Bool, sends: Bool) -> Bool {
            guard let state = State(rawValue: sync) else { return false }
            return state == .waiting ? checks : state.isPicked && sends
        }

        /// After «Синхронизировать выбранные»: what was sent or turned out otherwise meanwhile stays so.
        func picked(_ isPicked: Bool) -> State {
            switch self {
            case .add, .agreed: isPicked ? .agreed : .add
            case .behind, .chosen: isPicked ? .chosen : .behind
            default: self
            }
        }
    }

    enum Answer: Equatable, Sendable {
        /// The site doesn't have the title.
        case add
        /// The site's place is earlier than the file's.
        case behind
        /// The site is there already or further, or will hear of it from this Mac.
        case already
        /// It was decided otherwise by hand.
        case declined
        /// It doesn't have this title, but has one of the same name.
        case namesake

        var state: State {
            switch self {
            case .add: .add
            case .behind: .behind
            case .already: .left
            case .declined: .declined
            case .namesake: .namesake
            }
        }
    }

    /// Whether to send what was chosen: only when the site is as it was shown. `seen`: its place then.
    /// `isOurs`: that place was sent from here, for another title of the file on the same page.
    static func confirms(_ state: State, _ answer: Answer, seen: EpisodePlace?, now: EpisodePlace?, isOurs: Bool = false) -> Bool {
        switch state {
        case .agreed: answer == .add || (answer == .behind && isOurs)
        case .chosen: answer == .behind && (seen == now || isOurs)
        default: false
        }
    }

    /// What it is instead. Off the site's list since it was seen there: that was by hand.
    static func instead(_ state: State, _ answer: Answer) -> State { state == .chosen && answer == .add ? .declined : answer.state }

    /// The furthest watched one is what counts.
    static func last(_ episodes: [(season: String, episode: String)]) -> EpisodePlace? {
        episodes.compactMap { line in
            Int(line.season).flatMap { season in Int(line.episode).map { EpisodePlace(season: season, episode: $0) } }
        }.max()
    }

    /// Of the chosen titles that are one page, the one to send first: the site keeps one place, and it never goes back.
    static func furthest(_ titles: [(id: String, last: EpisodePlace?)]) -> String? {
        titles.compactMap { title in title.last.map { (title.id, $0) } }.max { $0.1 < $1.1 }?.0
    }

    /// `site`: where its list has you, `isOnSite`: whether the title is in it at all. `here`: the furthest watched or on
    /// its way to the site from this Mac. `isNewerHere`: watched here after the last day in the file. `isTakenOff`: the
    /// episode's mark or the whole title was taken off by hand. `kept`: «Оставить как есть» was said of this place.
    static func series(
        last: EpisodePlace?, site: EpisodePlace?, isOnSite: Bool, here: EpisodePlace? = nil, isNewerHere: Bool = false,
        isTakenOff: Bool = false, kept: EpisodePlace? = nil
    ) -> Answer {
        guard !isTakenOff else { return .declined }
        guard let last, !isNewerHere else { return .already }
        if let here, here >= last { return .already }
        guard isOnSite else { return .add }
        // In its list, but where isn't said: it can't be told whether that's behind.
        guard let site, site < last else { return .already }
        if let kept, kept >= last { return .declined }
        return .behind
    }

    static func film(isOnSite: Bool, isTakenOff: Bool = false) -> Answer { isOnSite ? .already : isTakenOff ? .declined : .add }

    /// Without asking: this Mac knows by itself that the site has it. `places`: where its list and its lines in the journal
    /// have you; nil in it: a film.
    static func isKnownOnSite(isSeries: Bool, last: EpisodePlace?, places: [EpisodePlace?]) -> Bool {
        guard isSeries else { return !places.isEmpty }
        guard let last else { return false }
        return places.contains { $0.map { $0 >= last } ?? false }
    }

    /// Several versions of a film have numbers of their own, and only one may be in the list.
    static func isNamesake(_ name: String, isSeries: Bool, among list: [(name: String, isSeries: Bool)]) -> Bool {
        let plain = MyShowsFile.plain(name)
        return !plain.isEmpty && list.contains { $0.isSeries == isSeries && MyShowsFile.plain($0.name) == plain }
    }

    /// The site's seasons may be numbered otherwise: then nothing is picked in its place.
    static func isOffered(_ last: EpisodePlace, among offered: [EpisodePlace]) -> Bool { offered.contains(last) }

    // MARK: How it goes

    enum Ending: Sendable { case through, stopped, failed }

    /// `isAsked`: something was asked for while it was ending. After a failure it isn't tried again by
    /// itself, unless it's another account that asks.
    static func goesOn(_ ending: Ending, isAsked: Bool, isSameAccount: Bool) -> Bool {
        isAsked && (ending != .failed || !isSameAccount)
    }

    /// The site's list may be this old for a first look, which spares it a big page per title. Before anything is sent
    /// it's always read anew.
    static func isRecent(_ read: Date, now: Date) -> Bool { (0 ..< 3600).contains(now.timeIntervalSince(read)) }

    /// The page, the list as it is now, the mark, and of a film its tick.
    static func sendRequests(_ count: Int) -> Int { count * 4 }

    /// Why the episode isn't there: as far as the voice-overs were looked through (`seen`).
    static func lacking(seen: Int, isWhole: Bool) -> String {
        isWhole ? State.noEpisode.reason : seen < 2 ? "серия не найдена в одной озвучке" : "серия не найдена в \(seen) озвучках, есть и другие"
    }

    // MARK: Which title it is

    /// A card of the search, by what's under its name («2011, США, Драмы»): one of another year needn't be opened.
    static func mayBe(_ name: String, details: String?) -> Bool {
        guard let year = MyShowsFile.Name(name).year, let said = details?.firstMatch(of: #/^\s*((19|20)\d\d)/#).flatMap({ Int($0.1) }) else { return true }
        return abs(said - year) <= 1
    }

    /// The rest of what the search found needn't be opened: a film of this very name and length, or a series of this name
    /// and the year or country the file says.
    static func isSettled(name: String, isSeries: Bool, minutes: Double, hasNamesakes: Bool, among candidates: [Candidate]) -> Bool {
        guard !hasNamesakes, case let .found(id) = match(name: name, isSeries: isSeries, minutes: minutes, hasNamesakes: false, among: candidates),
              let found = candidates.first(where: { $0.id == id })
        else { return false }
        guard isSeries else { return minutes > 0 && found.minutes.map { abs($0 - minutes) <= near } == true }
        let known = MyShowsFile.Name(name)
        return known.year.map { year in found.year.map { abs($0 - year) <= 1 } ?? false } ?? known.country.map { country in found.countries.contains { $0.contains(country) } } ?? false
    }

    struct Candidate: Equatable, Sendable {
        let id: String
        let names: [String?]
        let isSeries: Bool
        let minutes: Double?
        var year: Int?
        /// As the page has them; empty when it doesn't say.
        var countries: [String] = []
    }

    enum Match: Equatable, Sendable {
        case found(String)
        case missing
        /// Several, or one of another length.
        case unsure
    }

    /// The same length, give or take.
    private static let near = 3.0

    /// `hasNamesakes`: the file itself has several of this name, whatever is in brackets after it.
    static func match(name: String, isSeries: Bool, minutes: Double, hasNamesakes: Bool, among candidates: [Candidate]) -> Match {
        let known = MyShowsFile.Name(name)
        var same = candidates.filter { candidate in
            candidate.isSeries == isSeries && candidate.names.contains { MyShowsFile.isName(known.base, among: $0) || MyShowsFile.isName(name, among: $0) }
        }
        guard !same.isEmpty else { return .missing }
        // «Name (2011)», «Name (US)»: a page that says otherwise isn't it; one that says so is, over those that don't say.
        var isProven = false
        func narrow(_ says: (Candidate) -> Bool?) {
            let agreed = same.filter { says($0) == true }
            isProven = isProven || !agreed.isEmpty
            same = agreed.isEmpty ? same.filter { says($0) == nil } : agreed
        }
        if let year = known.year { narrow { $0.year.map { abs($0 - year) <= 1 } } }
        if let country = known.country { narrow { $0.countries.isEmpty ? nil : $0.countries.contains { $0.contains(country) } } }
        guard !same.isEmpty else { return .unsure }
        if same.count == 1, isProven, isSeries { return .found(same[0].id) }
        let near = same.filter { candidate in minutes > 0 && candidate.minutes.map { abs($0 - minutes) <= Self.near } == true }
        // A film is told from its remake by the length; a series' own is only an average.
        if same.count == 1, !hasNamesakes, isSeries || minutes == 0 || same[0].minutes == nil { return .found(same[0].id) }
        return near.count == 1 ? .found(near[0].id) : .unsure
    }
}
