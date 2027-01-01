import Foundation

struct MovieVoiceActing: Identifiable, Hashable, Codable {
    let name: String
    let voiceId: String
    let translatorId: String
    let isCamrip: String
    let isAds: String
    let isDirector: String
    let isPremium: Bool
    let isSelected: Bool
    let url: String?
    let id: UUID

    init(name: String, voiceId: String, translatorId: String, isCamrip: String, isAds: String, isDirector: String, isPremium: Bool, isSelected: Bool, url: String?, id: UUID = .init()) {
        self.name = name
        self.voiceId = voiceId
        self.translatorId = translatorId
        self.isCamrip = isCamrip
        self.isAds = isAds
        self.isDirector = isDirector
        self.isPremium = isPremium
        self.isSelected = isSelected
        self.url = url
        self.id = id
    }

    /// Tells it from the title's others: the site may list one voice-over twice under one number, the usual and the
    /// director's cut. An empty mark is the same as none.
    var variant: String {
        [translatorId, name, isCamrip == "1" ? "camrip" : "", isAds == "1" ? "ads" : "", isDirector == "1" ? "director" : ""].joined(separator: "|")
    }
}
