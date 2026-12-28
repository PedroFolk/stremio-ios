import Foundation

enum AppRoute: Hashable {
    case title(CatalogItem)
    case rules
}

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case explore
    case library
    case profile

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .explore: return "Explore"
        case .library: return "Library"
        case .profile: return "Profile"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .explore: return "safari.fill"
        case .library: return "bookmark.fill"
        case .profile: return "person.crop.circle.fill"
        }
    }
}
