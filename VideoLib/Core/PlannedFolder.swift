import Foundation

/// КиноЗал: which bookmark folders on the site are the «Буду смотреть» list: any named so or alike («Посмотреть»,
/// «Хочу посмотреть», «Watch later»).
enum PlannedFolder {
    private static let words = [
        "буду смотр", "буду посмотр", "посмотреть", "хочу", "потом", "позже", "планир", "в планах",
        "watch later", "watchlist", "watch list", "to watch",
    ]
    private static let opposite = ["не буду", "не хочу", "уже", "смотрел", "просмотрен"]

    static func matches(_ name: String) -> Bool {
        let name = name.lowercased().replacingOccurrences(of: "ё", with: "е")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.contains { name.contains($0) } && !opposite.contains { name.contains($0) }
    }
}
