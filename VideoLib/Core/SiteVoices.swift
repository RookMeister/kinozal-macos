import Foundation

/// Which episodes a series has on the site. Each voice-over has a list of its own, some of a season or two only: an episode
/// is there when any of them has it, and a mark goes with one that does. They're asked one by one, only as long as
/// something is wanting. Free of the app, so `scripts/tests` can check it.
struct SiteVoices: Codable, Equatable, Sendable {
    struct Offer: Equatable, Sendable {
        let key: String
        /// Premium, for an account without it: its episodes are there, but a mark can't go with it.
        var isClosed = false
    }

    /// What it's asked for; it's enough once that's found.
    enum Need: Equatable, Sendable {
        /// One to be marked.
        case mark(EpisodePlace)
        case places(Set<EpisodePlace>)
        case season(Int)
        case all
    }

    /// By the voice-over, by the season: the first and the last of each run of episodes, one after another.
    private var known: [String: [Int: [Int]]] = [:]
    /// When the first of them was read (since 1970).
    private var at: Double = 0

    /// The site adds episodes: after so long, what was wanting then is asked for anew.
    private static let lasting = 86400.0

    init() {}

    mutating func add(_ key: String, _ places: [EpisodePlace], now: Date) {
        if known.isEmpty { at = now.timeIntervalSince1970 }
        known[key] = Dictionary(grouping: places, by: \.season).mapValues { places in
            Set(places.map(\.episode)).sorted().reduce(into: []) { runs, episode in
                if let last = runs.last, last + 1 == episode { runs[runs.count - 1] = episode } else { runs += [episode, episode] }
            }
        }
    }

    func has(_ place: EpisodePlace, in key: String) -> Bool {
        guard let runs = known[key]?[place.season] else { return false }
        return stride(from: 0, to: runs.count - 1, by: 2).contains { runs[$0] <= place.episode && place.episode <= runs[$0 + 1] }
    }

    /// How many were looked through.
    var seen: Int { known.count }

    /// Of all that were looked through.
    var places: [EpisodePlace] {
        var all: Set<EpisodePlace> = []
        for (season, runs) in known.values.joined() {
            for number in stride(from: 0, to: runs.count - 1, by: 2) { for episode in runs[number] ... runs[number + 1] { all.insert(EpisodePlace(season: season, episode: episode)) } }
        }
        return all.sorted()
    }

    /// The first of these the episode can be marked with.
    func voice(for place: EpisodePlace, among offers: [Offer]) -> String? { offers.first { !$0.isClosed && has(place, in: $0.key) }?.key }

    func has(_ need: Need, among offers: [Offer]) -> Bool {
        switch need {
        case let .mark(place): voice(for: place, among: offers) != nil
        case let .places(all): all.allSatisfy { place in known.keys.contains { has(place, in: $0) } }
        case let .season(season): known.values.contains { $0[season] != nil }
        case .all: false
        }
    }

    /// Which to ask about now; nil: enough is known, or there are no more. `failed`: those that gave no answer.
    func next(_ need: Need, among offers: [Offer], failed: Set<String> = []) -> Offer? {
        has(need, among: offers) ? nil : offers.first { known[$0.key] == nil && !failed.contains($0.key) }
    }

    func isWhole(_ offers: [Offer]) -> Bool { offers.allSatisfy { known[$0.key] != nil } }
    func count(_ offers: [Offer]) -> Int { offers.count { known[$0.key] != nil } }

    /// What was read some time ago is enough while all that's needed is in it.
    func fresh(_ need: Need, among offers: [Offer], now: Date) -> SiteVoices {
        has(need, among: offers) || now.timeIntervalSince1970 - at < Self.lasting ? self : SiteVoices()
    }

    /// `first`: the title's own voice-overs, as the site or this app has them; the closed ones go last.
    static func ordered(_ offers: [Offer], first: [String]) -> [Offer] {
        func rank(_ offer: Offer) -> Int { offer.isClosed ? first.count + 1 : first.firstIndex(of: offer.key) ?? first.count }
        return offers.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}
