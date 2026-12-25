import SwiftUI

enum Tabs: Hashable, Identifiable {
    case home
    /// A section under «Каталог».
    case catalog(CatalogSection)
    case collections
    case search
    case watchingLater
    case bookmarks
    case downloads
    /// Every viewing this Mac knows of (see `Viewing`).
    case history
    case profile
    case upcoming
    case newEpisodes

    /// Its name in the top bar.
    var title: String {
        switch self {
        case .home: "Главная"
        case .search: "Поиск"
        case let .catalog(section): section.title
        case .collections: "Подборки"
        case .watchingLater: "Досмотреть"
        case .bookmarks: "Закладки"
        case .downloads: "Загрузки"
        case .history: "История"
        case .profile: "Профиль"
        case .upcoming: "Скоро выйдет"
        case .newEpisodes: "Новые серии"
        }
    }

    var image: String {
        switch self {
        case .home:
            "house"
        case .search:
            "magnifyingglass"
        case let .catalog(section):
            section.symbol
        case .collections:
            "film.stack"
        case .watchingLater:
            "clock.arrow.circlepath"
        case .bookmarks:
            "bookmark"
        case .downloads:
            "arrow.down.circle"
        case .history:
            "clock"
        case .profile:
            "person.crop.circle"
        case .upcoming:
            "calendar"
        case .newEpisodes:
            "bell"
        }
    }

    /// Its pages come from the site, which shows them to signed-in accounts only (not the downloads, nor the
    /// releases kept on this Mac).
    var needsSite: Bool {
        switch self {
        case .downloads, .history, .upcoming:
            false
        default:
            true
        }
    }

    /// Not shown with nobody signed in: only the search and Home are, and they ask to sign in.
    var needAccount: Bool {
        switch self {
        case .catalog, .collections, .watchingLater, .bookmarks, .profile, .newEpisodes, .downloads, .history, .upcoming:
            true
        default:
            false
        }
    }

    var id: Self {
        self
    }
}

enum Destinations: Hashable, Identifiable {
    case details(MovieSimple)
    /// The title's page with the voice-over and episode choice opened at once («Смотреть» on Home's banner).
    case watch(MovieSimple)
    case country(MovieCountry)
    /// One of Home's rows in full, with the titles the row already has: its first page.
    case category(Categories, [MovieSimple])
    case genre(MovieGenre)
    case collection(MoviesCollection)
    case customList([MovieSimple], String)
    case list(MovieList)
    case person(PersonSimple)

    static func fromNamed(_ item: some Named) -> Destinations {
        if let country = item as? MovieCountry {
            return .country(country)
        } else if let genre = item as? MovieGenre {
            return .genre(genre)
        } else if let person = item as? PersonSimple {
            return .person(person)
        } else if let list = item as? MovieList {
            return .list(list)
        } else if let collection = item as? MoviesCollection {
            return .collection(collection)
        }

        fatalError("Need \"named\" implementation")
    }

    var id: Self {
        self
    }
}
