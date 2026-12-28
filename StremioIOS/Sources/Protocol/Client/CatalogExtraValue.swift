import Foundation

struct CatalogExtraValue: Hashable, Sendable {
    var name: String
    var value: String

    init(name: String, value: String) {
        self.name = name
        self.value = value
    }

    static func search(_ query: String) -> CatalogExtraValue {
        CatalogExtraValue(name: "search", value: query)
    }

    static func skip(_ count: Int) -> CatalogExtraValue {
        CatalogExtraValue(name: "skip", value: String(count))
    }

    static func genre(_ genre: String) -> CatalogExtraValue {
        CatalogExtraValue(name: "genre", value: genre)
    }
}
