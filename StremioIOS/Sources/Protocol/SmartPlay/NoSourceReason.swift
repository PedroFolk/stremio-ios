import Foundation

/// Why Smart Play found nothing to play. Pure logic so it can be unit tested.
enum NoSourceReason: Equatable {
    /// Add-ons returned no streams at all.
    case noStreams
    /// Torrent sources were returned but Zero-P2P is on.
    case p2pBlocked
    /// Plain HTTP sources were returned but HTTPS-Only is on.
    case httpBlocked
    /// Only links that open in an external app (externalUrl / YouTube) were returned.
    case externalOnly
    /// Streams were returned but none is playable here.
    case noPlayable
    /// Only torrent sources were playable, and every one of them has 0 peers.
    case noActivePeers

    /// Returns the reason Smart Play has no recommendation. Call only when `best` is nil; pass the
    /// ranked list so "every playable source has 0 peers" can be told apart from the filters.
    static func evaluate(streams: [StreamSource], privacy: PrivacySettings, ranked: [RankedStream] = []) -> NoSourceReason {
        guard !streams.isEmpty else { return .noStreams }
        if !ranked.isEmpty, ranked.allSatisfy({ $0.peerHealth == .noPeers }) {
            return .noActivePeers
        }
        if privacy.blockP2P, streams.contains(where: \.isP2P) {
            return .p2pBlocked
        }
        if privacy.enforceHTTPS, streams.contains(where: isPlainHTTP) {
            return .httpBlocked
        }
        if streams.allSatisfy(isExternalOnly) {
            return .externalOnly
        }
        return .noPlayable
    }

    var title: String {
        switch self {
        case .p2pBlocked, .httpBlocked:
            return "No safe source found"
        case .noStreams:
            return "No sources found"
        case .externalOnly:
            return "Only external links found"
        case .noPlayable:
            return "No playable source found"
        case .noActivePeers:
            return "No sources with active peers"
        }
    }

    var message: String {
        switch self {
        case .noStreams:
            return "Your add-ons didn't return any sources for this title. Try another episode or add an add-on."
        case .p2pBlocked:
            return "Torrent sources were found, but Zero-P2P blocks them. Turn off Zero-P2P in Rules to stream torrent sources."
        case .httpBlocked:
            return "The sources found use plain HTTP, which HTTPS-Only blocks. Turn off HTTPS-Only in Rules to allow them."
        case .externalOnly:
            return "Your add-ons only returned links that open in an external app, so there is nothing to play here."
        case .noPlayable:
            return "None of the sources from your add-ons can be played in this app. Try another episode or add an add-on."
        case .noActivePeers:
            return "Every torrent source found has 0 peers right now, so none is recommended. Try again later or pick one from the list anyway."
        }
    }

    private static func isPlainHTTP(_ stream: StreamSource) -> Bool {
        guard !stream.isP2P, stream.isDirectURL, !stream.isHTTPS else { return false }
        return stream.playbackURL?.host?.isEmpty == false
    }

    private static func isExternalOnly(_ stream: StreamSource) -> Bool {
        let hasExternal = !(stream.externalUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(stream.ytId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasExternal && stream.playbackURL == nil && !stream.isP2P
    }
}
