import AVFoundation
import Foundation

enum PlaybackErrorMessage {
    static let generic = "Playback failed. Try another source."
    static let unsupportedFormat = "This format can't be played by the native player. Try another source or open it in an external player."
    static let network = "Couldn't reach the stream. Check your connection and try again."
    static let insecure = "iOS blocked this stream because it isn't served over HTTPS."
    static let unavailable = "This stream is no longer available. Try another source."

    static func message(for error: Error?) -> String {
        guard let error else { return generic }
        if let privacy = error as? PrivacyError {
            return privacy.errorDescription ?? generic
        }
        if let torrent = error as? TorrentStreamError {
            return torrent.errorDescription ?? generic
        }
        let nsError = error as NSError
        if nsError.domain == AVFoundationErrorDomain,
           let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError,
           let message = urlMessage(for: underlying) {
            return message
        }
        if let message = urlMessage(for: nsError) {
            return message
        }
        if nsError.domain == AVFoundationErrorDomain, let code = AVError.Code(rawValue: nsError.code) {
            return avMessage(for: code)
        }
        return generic
    }

    static func isFormatProblem(_ error: Error?) -> Bool {
        message(for: error) == unsupportedFormat
    }

    private static func avMessage(for code: AVError.Code) -> String {
        switch code {
        case .fileFormatNotRecognized, .decoderNotFound, .failedToParse, .formatUnsupported, .decodeFailed,
             .undecodableMediaData, .incompatibleAsset:
            return unsupportedFormat
        case .contentIsUnavailable, .noLongerPlayable, .fileFailedToParse:
            return unavailable
        default:
            return generic
        }
    }

    private static func urlMessage(for error: NSError) -> String? {
        guard error.domain == NSURLErrorDomain else { return nil }
        switch error.code {
        case NSURLErrorAppTransportSecurityRequiresSecureConnection:
            return insecure
        case NSURLErrorFileDoesNotExist, NSURLErrorResourceUnavailable, NSURLErrorBadServerResponse:
            return unavailable
        default:
            return network
        }
    }
}
