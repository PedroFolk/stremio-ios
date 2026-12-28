import Foundation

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
        let lists: [[CatalogItem]] = await Self.orderedResults(addons.filter(\.isEnabled)) { addon in
            guard let manifest = try? await self.resolvedManifest(for: addon), manifest.supportsSearch else {
                return nil
            }
            let perCatalog: [[CatalogItem]] = await Self.orderedResults(manifest.searchCatalogs) { catalog in
                try? await self.catalog(addon: addon, type: catalog.type, id: catalog.id, extra: [.search(trimmed)])
            }
            return perCatalog.flatMap { $0 }
        }
        return Self.dedupedItems(lists)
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
