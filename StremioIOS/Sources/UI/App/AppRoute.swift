import Foundation

enum AppRoute: Hashable {
    case title(CatalogItem)
    case rules
}

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case library
    case search

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .library: return "Library"
        case .search: return "Search"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "bookmark.fill"
        case .search: return "magnifyingglass"
        }
    }
}
