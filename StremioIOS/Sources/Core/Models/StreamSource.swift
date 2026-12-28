import Foundation

struct StreamProxyHeaders: Codable, Hashable {
    var request: [String: String]?
    var response: [String: String]?

    init(request: [String: String]? = nil, response: [String: String]? = nil) {
        self.request = request
        self.response = response
    }

    enum CodingKeys: String, CodingKey {
        case request, response
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        request = container.lossy([String: String].self, forKey: .request)
        response = container.lossy([String: String].self, forKey: .response)
    }
}

struct StreamBehaviorHints: Codable, Hashable {
    var bingeGroup: String?
    var filename: String?
    var videoSize: Int64?
    var videoHash: String?
    var notWebReady: Bool?
    var proxyHeaders: StreamProxyHeaders?
    /// Not part of the Stremio spec; read only if an add-on happens to send it.
    var seeders: Int?

    init(
        bingeGroup: String? = nil,
        filename: String? = nil,
        videoSize: Int64? = nil,
        videoHash: String? = nil,
        notWebReady: Bool? = nil,
        proxyHeaders: StreamProxyHeaders? = nil,
        seeders: Int? = nil
    ) {
        self.bingeGroup = bingeGroup
        self.filename = filename
        self.videoSize = videoSize
        self.videoHash = videoHash
        self.notWebReady = notWebReady
        self.proxyHeaders = proxyHeaders
        self.seeders = seeders
    }

    enum CodingKeys: String, CodingKey {
        case bingeGroup, filename, videoSize, videoHash, notWebReady, proxyHeaders, seeders
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bingeGroup = container.lossyString(forKey: .bingeGroup)
        filename = container.lossyString(forKey: .filename)
        videoSize = container.lossyInt64(forKey: .videoSize)
        videoHash = container.lossyString(forKey: .videoHash)
        notWebReady = container.lossyBool(forKey: .notWebReady)
        proxyHeaders = container.lossy(StreamProxyHeaders.self, forKey: .proxyHeaders)
        seeders = container.lossyInt(forKey: .seeders).flatMap { $0 >= 0 ? $0 : nil }
    }
}

struct StreamSource: Codable, Hashable, Identifiable {
    var url: String?
    var ytId: String?
    var infoHash: String?
    var fileIdx: Int?
    var externalUrl: String?
    var name: String?
    var title: String?
    var description: String?
    var behaviorHints: StreamBehaviorHints?
    var sources: [String]?
    var addonName: String?

    init(
        url: String? = nil,
        ytId: String? = nil,
        infoHash: String? = nil,
        fileIdx: Int? = nil,
        externalUrl: String? = nil,
        name: String? = nil,
        title: String? = nil,
        description: String? = nil,
        behaviorHints: StreamBehaviorHints? = nil,
        sources: [String]? = nil,
        addonName: String? = nil
    ) {
        self.url = url
        self.ytId = ytId
        self.infoHash = infoHash
        self.fileIdx = fileIdx
        self.externalUrl = externalUrl
        self.name = name
        self.title = title
        self.description = description
        self.behaviorHints = behaviorHints
        self.sources = sources
        self.addonName = addonName
    }

    enum CodingKeys: String, CodingKey {
        case url, ytId, infoHash, fileIdx, externalUrl, name, title, description, behaviorHints, sources, addonName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        url = container.lossyString(forKey: .url)
        ytId = container.lossyString(forKey: .ytId)
        infoHash = container.lossyString(forKey: .infoHash)
        fileIdx = container.lossyInt(forKey: .fileIdx)
        externalUrl = container.lossyString(forKey: .externalUrl)
        name = container.lossyString(forKey: .name)
        title = container.lossyString(forKey: .title)
        description = container.lossyString(forKey: .description)
        behaviorHints = container.lossy(StreamBehaviorHints.self, forKey: .behaviorHints)
        sources = container.lossyArray(String.self, forKey: .sources)
        addonName = container.lossyString(forKey: .addonName)
    }

    var id: String {
        if let url, !url.isEmpty {
            return url
        }
        if let infoHash, !infoHash.isEmpty {
            return "\(infoHash):\(fileIdx ?? 0)"
        }
        return [ytId, externalUrl, name, title].compactMap { $0 }.first { !$0.isEmpty } ?? ""
    }

    var playbackURL: URL? {
        guard let url = url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
            return nil
        }
        return URL(string: url)
    }

    var isDirectURL: Bool {
        guard let scheme = urlScheme else { return false }
        return scheme == "http" || scheme == "https"
    }

    var isHTTPS: Bool {
        urlScheme == "https"
    }

    var isP2P: Bool {
        if let infoHash, !infoHash.isEmpty {
            return true
        }
        return urlScheme == "magnet"
    }

    var displayText: String {
        [title, description, name].compactMap { $0 }.first { !$0.isEmpty } ?? ""
    }

    private var urlScheme: String? {
        playbackURL?.scheme?.lowercased()
    }
}
