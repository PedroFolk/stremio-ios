import Foundation

struct AddonResource: Codable, Hashable {
    var name: String
    var types: [String]?
    var idPrefixes: [String]?

    init(name: String, types: [String]? = nil, idPrefixes: [String]? = nil) {
        self.name = name
        self.types = types
        self.idPrefixes = idPrefixes
    }

    enum CodingKeys: String, CodingKey {
        case name, types, idPrefixes
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(String.self) {
            name = value
            types = nil
            idPrefixes = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        types = container.lossyArray(String.self, forKey: .types)
        idPrefixes = container.lossyArray(String.self, forKey: .idPrefixes)
    }
}

struct CatalogExtra: Codable, Hashable {
    var name: String
    var isRequired: Bool?
    var options: [String]?

    init(name: String, isRequired: Bool? = nil, options: [String]? = nil) {
        self.name = name
        self.isRequired = isRequired
        self.options = options
    }

    enum CodingKeys: String, CodingKey {
        case name, isRequired, options
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        isRequired = container.lossyBool(forKey: .isRequired)
        options = container.stringList(forKey: .options)
    }

    var required: Bool {
        isRequired ?? false
    }
}

struct AddonCatalog: Codable, Hashable {
    var type: String
    var id: String
    var name: String?
    var extra: [CatalogExtra]

    init(type: String, id: String, name: String? = nil, extra: [CatalogExtra] = []) {
        self.type = type
        self.id = id
        self.name = name
        self.extra = extra
    }

    enum CodingKeys: String, CodingKey {
        case type, id, name, extra
    }

    private enum LegacyKeys: String, CodingKey {
        case extraSupported, extraRequired
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        type = try container.decode(String.self, forKey: .type)
        id = try container.decode(String.self, forKey: .id)
        name = container.lossyString(forKey: .name)
        var extras = container.lossyArray(CatalogExtra.self, forKey: .extra) ?? []
        let supported = legacy.stringList(forKey: .extraSupported) ?? []
        let requiredNames = legacy.stringList(forKey: .extraRequired) ?? []
        for extraName in supported + requiredNames where !extras.contains(where: { $0.name == extraName }) {
            extras.append(CatalogExtra(name: extraName, isRequired: requiredNames.contains(extraName)))
        }
        extra = extras
    }

    var key: String {
        "\(type)/\(id)"
    }

    var supportsSearch: Bool {
        extra.contains { $0.name == "search" }
    }

    var requiresExtra: Bool {
        extra.contains { $0.required }
    }
}

struct AddonManifest: Codable, Hashable, Identifiable {
    var id: String
    var version: String
    var name: String
    var description: String?
    var logo: String?
    var resources: [AddonResource]
    var types: [String]
    var catalogs: [AddonCatalog]
    var idPrefixes: [String]?

    init(
        id: String,
        version: String = "0.0.0",
        name: String,
        description: String? = nil,
        logo: String? = nil,
        resources: [AddonResource] = [],
        types: [String] = [],
        catalogs: [AddonCatalog] = [],
        idPrefixes: [String]? = nil
    ) {
        self.id = id
        self.version = version
        self.name = name
        self.description = description
        self.logo = logo
        self.resources = resources
        self.types = types
        self.catalogs = catalogs
        self.idPrefixes = idPrefixes
    }

    enum CodingKeys: String, CodingKey {
        case id, version, name, description, logo, resources, types, catalogs, idPrefixes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        version = container.lossyString(forKey: .version) ?? "0.0.0"
        name = container.lossyString(forKey: .name) ?? id
        description = container.lossyString(forKey: .description)
        logo = container.lossyString(forKey: .logo)
        resources = container.lossyArray(AddonResource.self, forKey: .resources) ?? []
        types = container.lossyArray(String.self, forKey: .types) ?? []
        catalogs = container.lossyArray(AddonCatalog.self, forKey: .catalogs) ?? []
        idPrefixes = container.lossyArray(String.self, forKey: .idPrefixes)
    }

    var supportsSearch: Bool {
        catalogs.contains { $0.supportsSearch }
    }

    var searchCatalogs: [AddonCatalog] {
        catalogs.filter { $0.supportsSearch }
    }

    func supports(resource: String, type: String, id: String? = nil) -> Bool {
        if resource == "catalog", catalogs.contains(where: { $0.type == type }) {
            return true
        }
        return resources.contains { entry in
            guard entry.name == resource else { return false }
            let declaredTypes = entry.types ?? types
            if !declaredTypes.isEmpty, !declaredTypes.contains(type) {
                return false
            }
            let prefixes = entry.idPrefixes ?? idPrefixes ?? []
            if let id, !prefixes.isEmpty {
                return prefixes.contains { id.hasPrefix($0) }
            }
            return true
        }
    }
}
