import Foundation

struct CatalogResponse: Decodable {
    var metas: [CatalogItem]

    enum CodingKeys: String, CodingKey {
        case metas
    }

    init(metas: [CatalogItem]) {
        self.metas = metas
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        metas = container.lossyArray(CatalogItem.self, forKey: .metas) ?? []
    }
}

struct MetaResponse: Decodable {
    var meta: MetaDetail?

    enum CodingKeys: String, CodingKey {
        case meta
    }

    init(meta: MetaDetail?) {
        self.meta = meta
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        meta = container.lossy(MetaDetail.self, forKey: .meta)
    }
}

struct StreamsResponse: Decodable {
    var streams: [StreamSource]

    enum CodingKeys: String, CodingKey {
        case streams
    }

    init(streams: [StreamSource]) {
        self.streams = streams
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        streams = container.lossyArray(StreamSource.self, forKey: .streams) ?? []
    }
}
