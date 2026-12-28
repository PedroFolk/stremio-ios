import Foundation

enum AddonClientError: Error, Equatable {
    case invalidURL
    case badStatus(Int)
    case notFound
}

extension AddonClientError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "This add-on URL is not valid."
        case .badStatus(let code):
            return "The add-on responded with an error (HTTP \(code))."
        case .notFound:
            return "No add-on could provide this content."
        }
    }
}
