import Foundation

enum StremioAuthError: Error, Equatable {
    case api(String)
    case badStatus(Int)
    case invalidResponse
    case invalidURL
    case missingCredentials
    case notSignedIn
}

extension StremioAuthError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .api(let message):
            return message
        case .badStatus(let code):
            return "Stremio responded with an error (HTTP \(code))."
        case .invalidResponse:
            return "Stremio returned an unexpected response."
        case .invalidURL:
            return "The Stremio API address is not valid."
        case .missingCredentials:
            return "Enter your Stremio email and password."
        case .notSignedIn:
            return "Sign in to your Stremio account first."
        }
    }
}
