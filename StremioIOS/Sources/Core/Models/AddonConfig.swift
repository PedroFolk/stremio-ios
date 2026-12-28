import Foundation

struct AddonConfig: Codable, Hashable, Identifiable {
    var manifestURL: String
    var isEnabled: Bool
    var name: String?
    var manifest: AddonManifest?

    init(manifestURL: String, isEnabled: Bool = true, name: String? = nil, manifest: AddonManifest? = nil) {
        self.manifestURL = manifestURL
        self.isEnabled = isEnabled
        self.name = name ?? manifest?.name
        self.manifest = manifest
    }

    enum CodingKeys: String, CodingKey {
        case manifestURL, isEnabled, name, manifest
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        manifestURL = try container.decode(String.self, forKey: .manifestURL)
        isEnabled = container.lossyBool(forKey: .isEnabled) ?? true
        name = container.lossyString(forKey: .name)
        manifest = container.lossy(AddonManifest.self, forKey: .manifest)
    }

    var id: String {
        manifestURL
    }

    var displayName: String {
        if let name, !name.isEmpty {
            return name
        }
        if let manifestName = manifest?.name, !manifestName.isEmpty {
            return manifestName
        }
        return URL(string: manifestURL)?.host ?? "Add-on"
    }
}
