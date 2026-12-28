import Foundation

protocol AddonProviding: Sendable {
    func addon(from rawURL: String) async throws -> AddonConfig
    func fetchManifest(url: String) async throws -> AddonManifest
    func catalog(addon: AddonConfig, type: String, id: String, extra: [CatalogExtraValue]) async throws -> [CatalogItem]
    func meta(addon: AddonConfig, type: String, id: String) async throws -> MetaDetail
    func streams(addon: AddonConfig, type: String, videoId: String) async throws -> [StreamSource]
    func catalogs(addons: [AddonConfig], type: String) async -> [CatalogItem]
    func search(_ query: String, addons: [AddonConfig]) async -> [CatalogItem]
    func meta(addons: [AddonConfig], type: String, id: String) async throws -> MetaDetail
    func streams(addons: [AddonConfig], type: String, videoId: String) async -> [StreamSource]
}

extension AddonProviding {
    func catalog(addon: AddonConfig, type: String, id: String) async throws -> [CatalogItem] {
        try await catalog(addon: addon, type: type, id: id, extra: [])
    }
}
