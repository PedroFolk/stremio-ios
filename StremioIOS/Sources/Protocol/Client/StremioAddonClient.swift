import Foundation

struct StremioAddonClient: AddonProviding {
    static let defaultAddonURL = "https://v3-cinemeta.strem.io/manifest.json"

    static var defaultAddon: AddonConfig {
        AddonConfig(manifestURL: defaultAddonURL, isEnabled: true, name: "Cinemeta")
    }

    let session: URLSession
    let validator: PrivacyURLValidator
    let staticCatalogCache: StaticCatalogCache

    init(session: URLSession, validator: PrivacyURLValidator, staticCatalogCache: StaticCatalogCache = StaticCatalogCache()) {
        self.session = session
        self.validator = validator
        self.staticCatalogCache = staticCatalogCache
    }

    init(privacy: PrivacySettings = .default) {
        self.init(
            session: PrivateURLSessionFactory.makeSession(settings: privacy),
            validator: PrivacyURLValidator(settings: privacy)
        )
    }

    func manifestURL(from rawURL: String) throws -> URL {
        guard let url = AddonURLBuilder.normalizeManifestURL(rawURL) else {
            throw AddonClientError.invalidURL
        }
        try validator.validate(url)
        return url
    }

    func baseURL(for addon: AddonConfig) throws -> String {
        AddonURLBuilder.baseURL(forManifest: try manifestURL(from: addon.manifestURL))
    }

    func addon(from rawURL: String) async throws -> AddonConfig {
        let url = try manifestURL(from: rawURL)
        let manifest = try await get(url, as: AddonManifest.self)
        return AddonConfig(manifestURL: url.absoluteString, isEnabled: true, manifest: manifest)
    }

    func fetchManifest(url: String) async throws -> AddonManifest {
        try await get(try manifestURL(from: url), as: AddonManifest.self)
    }

    func catalog(addon: AddonConfig, type: String, id: String, extra: [CatalogExtraValue]) async throws -> [CatalogItem] {
        let url = try resourceURL(addon: addon, resource: "catalog", type: type, id: id, extra: extra)
        return try await get(url, as: CatalogResponse.self).metas
    }

    func meta(addon: AddonConfig, type: String, id: String) async throws -> MetaDetail {
        let url = try resourceURL(addon: addon, resource: "meta", type: type, id: id)
        guard let meta = try await get(url, as: MetaResponse.self).meta else {
            throw AddonClientError.notFound
        }
        return meta
    }

    func streams(addon: AddonConfig, type: String, videoId: String) async throws -> [StreamSource] {
        let url = try resourceURL(addon: addon, resource: "stream", type: type, id: videoId)
        return try await get(url, as: StreamsResponse.self).streams
    }

    private func resourceURL(
        addon: AddonConfig,
        resource: String,
        type: String,
        id: String,
        extra: [CatalogExtraValue] = []
    ) throws -> URL {
        let base = try baseURL(for: addon)
        guard let url = AddonURLBuilder.resourceURL(base: base, resource: resource, type: type, id: id, extra: extra) else {
            throw AddonClientError.invalidURL
        }
        return url
    }

    private func get<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        try validator.validate(url)
        let (data, response) = try await session.data(from: url)
        if let finalURL = response.url {
            try validator.validate(finalURL)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AddonClientError.badStatus(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
