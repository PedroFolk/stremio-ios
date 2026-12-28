import Foundation

struct PlayerRequest: Identifiable {
    let id = UUID()
    let metaId: String
    let type: String
    let name: String
    let poster: String?
    let background: String?
    let videoId: String?
    let season: Int?
    let episode: Int?
    let stream: StreamSource

    var episodeLabel: String? {
        guard let season, let episode else { return nil }
        return "S\(season) · E\(episode)"
    }
}
