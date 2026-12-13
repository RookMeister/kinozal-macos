import Foundation

/// КиноЗал: the kinds of title under «Каталог» in the sidebar.
enum CatalogSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case films
    case series
    case cartoons
    case anime
    case shows

    var id: Self { self }

    var title: String {
        switch self {
        case .films: "Фильмы"
        case .series: "Сериалы"
        case .cartoons: "Мультфильмы"
        case .anime: "Аниме"
        case .shows: "Передачи и шоу"
        }
    }

    var symbol: String {
        switch self {
        case .films: "film"
        case .series: "tv"
        case .cartoons: "sparkles.tv"
        case .anime: "wand.and.stars"
        case .shows: "theatermasks"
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
        }
    }
}
