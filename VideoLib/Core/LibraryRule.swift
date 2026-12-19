import Foundation

/// How the journal and the site's card of a title make one line of the library. Free of the rest of the app, so
/// `scripts/tests` can check it.
enum LibraryRule {
    /// Whether this Mac's own last viewing says where you are, rather than the site's card: always, unless the site has
    /// you on something else on a later day (watched on the TV since).
    static func usesOwn(_ own: Date, site: Date?, samePlace: Bool, calendar: Calendar = .current) -> Bool {
        guard let site, !samePlace else { return true }
        return calendar.startOfDay(for: site) <= calendar.startOfDay(for: own)
    }

    /// There is more to watch, how much isn't known.
    static let more = "смотреть дальше"

    /// «смотреть ещё 12 серий в 2 сезоне», which the site says from its own place, as it is from where you really are.
    /// nil: nothing left.
    static func left(_ text: String?, site: EpisodePlace?, own: EpisodePlace?) -> String? {
        guard let site, let own, site != own else { return text }
        guard site.season == own.season else { return more }
        let ahead = own.episode - site.episode
        let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text.isEmpty { return ahead > 0 ? nil : "смотреть ещё \(episodes(-ahead))" }
        // «следующий 4 сезон», «доступна 7 серия от …»: the season is watched up to the site's place.
        guard let match = text.firstMatch(of: #/ещ[её]\s+(\d+)\s+\S+/#.ignoresCase()), let count = Int(match.1) else {
            return ahead > 0 ? text : "смотреть ещё \(episodes(-ahead))"
        }
        let left = count - ahead
        return left > 0 ? text.replacingCharacters(in: match.range, with: "ещё \(episodes(left))") : nil
    }

    private static func episodes(_ count: Int) -> String {
        let (ten, hundred) = (count % 10, count % 100)
        let word = ten == 1 && hundred != 11 ? "серию" : (2 ... 4).contains(ten) && !(12 ... 14).contains(hundred) ? "серии" : "серий"
        return "\(count) \(word)"
    }
}
