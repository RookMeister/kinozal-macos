import Defaults
import Foundation

extension Defaults.Keys {
    /// By the title's number, then the voice-over's.
    static let voiceSeasons = Key<[String: [String: VoiceSeasons]]>("voice_seasons", default: [:])
}

extension VoiceSeasons: Defaults.Serializable {
    init(_ seasons: [MovieSeason], now: Date = .now) {
        self.init(seasons: seasons.map { Season(id: $0.seasonId, name: $0.name) }, readAt: now)
    }

    static func keep(_ voices: [String: VoiceSeasons], titleId: String) {
        var titles = Defaults[.voiceSeasons]
        titles[titleId] = voices
        Defaults[.voiceSeasons] = trimmed(titles, limit: 200)
    }
}
