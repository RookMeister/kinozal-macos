import Foundation

/// КиноЗал: the kinds of title under «Каталог» in the sidebar, and the announcements (under «Главная»).
enum CatalogSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    /// What the site has announced and doesn't have yet.
    case announced
    case films
    case series
    case cartoons
    case anime
    case shows

    /// Those under «Каталог».
    static let kinds: [Self] = [.films, .series, .cartoons, .anime, .shows]

    var id: Self { self }

    var title: String {
        switch self {
        case .films: "Фильмы"
        case .series: "Сериалы"
        case .cartoons: "Мультфильмы"
        case .anime: "Аниме"
        case .shows: "Передачи и шоу"
        case .announced: "Анонсы"
        }
    }

    var symbol: String {
        switch self {
        case .films: "film"
        case .series: "tv"
        case .cartoons: "sparkles.tv"
        case .anime: "wand.and.stars"
        case .shows: "theatermasks"
        case .announced: "megaphone"
        }
    }

    /// The section in the site's addresses (the first part of a title's path too).
    var path: String {
        switch self {
        case .films: "films"
        case .series: "series"
        case .cartoons: "cartoons"
        case .anime: "animation"
        case .shows: "show"
        case .announced: "announce"
        }
    }
}
