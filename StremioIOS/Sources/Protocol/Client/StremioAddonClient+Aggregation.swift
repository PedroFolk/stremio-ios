import Foundation

struct SearchHits: Sendable {
    var remote: [CatalogItem]
    var local: [CatalogItem]
}

extension StremioAddonClient {
    func resolvedManifest(for addon: AddonConfig) async throws -> AddonManifest {
        if let manifest = addon.manifest {
            return manifest
        }
        return try await fetchManifest(url: addon.manifestURL)
    }

    func catalogs(addons: [AddonConfig], type: String) async -> [CatalogItem] {
        let lists: [[CatalogItem]] = await Self.orderedResults(addons.filter(\.isEnabled)) { addon in
            guard let manifest = try? await self.resolvedManifest(for: addon),
                  let catalog = manifest.catalogs.first(where: { $0.type == type && !$0.requiresExtra }) else {
                return nil
            }
            return try? await self.catalog(addon: addon, type: catalog.type, id: catalog.id, extra: [])
        }
        return Self.dedupedItems(lists)
    }

    func search(_ query: String, addons: [AddonConfig]) async -> [CatalogItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let hits: [SearchHits] = await Self.orderedResults(addons.filter(\.isEnabled)) { addon in
            guard let manifest = try? await self.resolvedManifest(for: addon) else {
                return nil
            }
            let catalogs = manifest.catalogs.filter { $0.supportsSearch || !$0.requiresExtra }
            guard !catalogs.isEmpty else { return nil }
            let perCatalog: [SearchHits] = await Self.orderedResults(catalogs) { catalog in
                if catalog.supportsSearch {
                    guard let items = try? await self.catalog(
                        addon: addon,
                        type: catalog.type,
                        id: catalog.id,
                        extra: [.search(trimmed)]
                    ) else {
                        return nil
                    }
                    return SearchHits(remote: items, local: [])
                }
                guard let items = try? await self.staticCatalogItems(addon: addon, catalog: catalog) else {
                    return nil
                }
                return SearchHits(remote: [], local: Self.items(items, matching: trimmed))
            }
            return SearchHits(
                remote: perCatalog.flatMap(\.remote),
                local: perCatalog.flatMap(\.local)
            )
        }
        return Self.dedupedItems([hits.flatMap(\.remote), hits.flatMap(\.local)])
    }

    func staticCatalogItems(addon: AddonConfig, catalog: AddonCatalog) async throws -> [CatalogItem] {
        let key = "\(addon.manifestURL)|\(catalog.key)"
        if let cached = staticCatalogCache.items(for: key) {
            return cached
        }
        let items = try await self.catalog(addon: addon, type: catalog.type, id: catalog.id, extra: [])
        staticCatalogCache.store(items, for: key)
        return items
    }

    static func items(_ items: [CatalogItem], matching query: String) -> [CatalogItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return items.filter { item in
            item.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    func meta(addons: [AddonConfig], type: String, id: String) async throws -> MetaDetail {
        let enabled = addons.filter(\.isEnabled)
        let found: MetaDetail? = await withTaskGroup(of: (Int, MetaDetail?).self) { group in
            for (index, addon) in enabled.enumerated() {
                group.addTask {
                    let value = try? await self.metaIfSupported(addon: addon, type: type, id: id)
                    return (index, value)
                }
            }
            var outcomes = [MetaDetail??](repeating: nil, count: enabled.count)
            for await (index, value) in group {
                outcomes[index] = .some(value)
                for outcome in outcomes {
                    guard let settled = outcome else { break }
                    if let meta = settled {
                        group.cancelAll()
                        return meta
                    }
                }
            }
            return nil
        }
        guard let found else {
            throw AddonClientError.notFound
        }
        return found
    }

    func streams(addons: [AddonConfig], type: String, videoId: String) async -> [StreamSource] {
        let lists: [[StreamSource]] = await Self.orderedResults(addons.filter(\.isEnabled)) { addon in
            guard let manifest = try? await self.resolvedManifest(for: addon),
                  manifest.supports(resource: "stream", type: type, id: videoId),
                  let streams = try? await self.streams(addon: addon, type: type, videoId: videoId) else {
                return nil
            }
            let name = Self.addonName(addon: addon, manifest: manifest)
            return streams.map { stream in
                var tagged = stream
                tagged.addonName = name
                return tagged
            }
        }
        var seen = Set<String>()
        var result: [StreamSource] = []
        for stream in lists.flatMap({ $0 }) {
            let key = stream.id
            if !key.isEmpty {
                guard seen.insert(key).inserted else { continue }
            }
            result.append(stream)
        }
        return result
    }

    private func metaIfSupported(addon: AddonConfig, type: String, id: String) async throws -> MetaDetail? {
        let manifest = try await resolvedManifest(for: addon)
        guard manifest.supports(resource: "meta", type: type, id: id) else { return nil }
        return try await meta(addon: addon, type: type, id: id)
    }

    static func addonName(addon: AddonConfig, manifest: AddonManifest) -> String {
        if let name = addon.name, !name.isEmpty {
            return name
        }
        if !manifest.name.isEmpty {
            return manifest.name
        }
        return addon.displayName
    }

    static func dedupedItems(_ lists: [[CatalogItem]]) -> [CatalogItem] {
        var seen = Set<String>()
        var result: [CatalogItem] = []
        for item in lists.flatMap({ $0 }) where seen.insert(item.id).inserted {
            result.append(item)
        }
        return result
    }

    static func orderedResults<Input: Sendable, Output: Sendable>(
        _ inputs: [Input],
        _ transform: @escaping @Sendable (Input) async -> Output?
    ) async -> [Output] {
        await withTaskGroup(of: (Int, Output?).self) { group in
            for (index, input) in inputs.enumerated() {
                group.addTask {
                    let value = await transform(input)
                    return (index, value)
                }
            }
            var collected: [(Int, Output)] = []
            for await (index, value) in group {
                if let value {
                    collected.append((index, value))
                }
            }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}
