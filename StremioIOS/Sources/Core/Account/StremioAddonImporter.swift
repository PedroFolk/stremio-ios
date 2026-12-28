import Foundation

struct StremioAddonMergeResult: Equatable {
    var addons: [AddonConfig]
    var importedCount: Int
    var skippedCount: Int
}

enum StremioAddonImporter {
    static func importableURL(from transportURL: String) -> URL? {
        let trimmed = transportURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        guard lowered.hasPrefix("https://") || lowered.hasPrefix("stremio://") else { return nil }
        guard let url = AddonURLBuilder.normalizeManifestURL(trimmed), url.scheme?.lowercased() == "https" else {
            return nil
        }
        return url
    }

    static func deduplicationKey(for manifestURL: String) -> String {
        let normalized = AddonURLBuilder.normalizeManifestURL(manifestURL)?.absoluteString ?? manifestURL
        guard var components = URLComponents(string: normalized) else { return normalized }
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        return components.string ?? normalized
    }

    static func merge(existing: [AddonConfig], remote: [StremioRemoteAddon]) -> StremioAddonMergeResult {
        var addons = existing
        var indexByKey: [String: Int] = [:]
        for (index, addon) in existing.enumerated() {
            let key = deduplicationKey(for: addon.manifestURL)
            if indexByKey[key] == nil {
                indexByKey[key] = index
            }
        }
        var imported = 0
        var skipped = 0
        for remoteAddon in remote {
            guard let url = importableURL(from: remoteAddon.transportUrl) else {
                skipped += 1
                continue
            }
            let key = deduplicationKey(for: url.absoluteString)
            if let index = indexByKey[key] {
                if addons[index].manifest == nil, let manifest = remoteAddon.manifest {
                    addons[index].manifest = manifest
                    if addons[index].name == nil {
                        addons[index].name = manifest.name
                    }
                }
                continue
            }
            indexByKey[key] = addons.count
            addons.append(AddonConfig(manifestURL: url.absoluteString, isEnabled: true, manifest: remoteAddon.manifest))
            imported += 1
        }
        return StremioAddonMergeResult(addons: addons, importedCount: imported, skippedCount: skipped)
    }
}
