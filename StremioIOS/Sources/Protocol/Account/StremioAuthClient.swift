import Foundation

struct StremioAccountSession: Equatable {
    var authKey: String
    var email: String
}

extension StremioAccountSession: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String {
        "StremioAccountSession(email: \(email), authKey: <redacted>)"
    }

    var debugDescription: String {
        description
    }
}

struct StremioAuthClient {
    static let apiBaseURL = "https://api.strem.io/api"

    let session: URLSession
    let validator: PrivacyURLValidator
    let baseURL: String

    init(session: URLSession, validator: PrivacyURLValidator, baseURL: String = StremioAuthClient.apiBaseURL) {
        self.session = session
        self.validator = validator
        self.baseURL = baseURL
    }

    init(privacy: PrivacySettings = .default) {
        self.init(
            session: PrivateURLSessionFactory.makeSession(settings: privacy),
            validator: PrivacyURLValidator(settings: privacy)
        )
    }

    func login(email: String, password: String) async throws -> StremioAccountSession {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            throw StremioAuthError.missingCredentials
        }
        let body = StremioLoginRequest(email: trimmedEmail, password: password)
        let result = try await post("login", body: body, as: StremioLoginResult.self)
        guard let authKey = result.authKey, !authKey.isEmpty else {
            throw StremioAuthError.invalidResponse
        }
        let resolvedEmail = result.email.flatMap { $0.isEmpty ? nil : $0 } ?? trimmedEmail
        return StremioAccountSession(authKey: authKey, email: resolvedEmail)
    }

    func addonCollection(authKey: String) async throws -> [StremioRemoteAddon] {
        guard !authKey.isEmpty else { throw StremioAuthError.notSignedIn }
        let body = StremioAddonCollectionRequest(authKey: authKey)
        return try await post("addonCollectionGet", body: body, as: StremioAddonCollectionResult.self).addons
    }

    func endpoint(_ method: String) throws -> URL {
        guard let url = URL(string: "\(baseURL)/\(method)"), url.scheme?.lowercased() == "https" else {
            throw StremioAuthError.invalidURL
        }
        try validator.validate(url)
        return url
    }

    private func post<Body: Encodable, Value: Decodable>(_ method: String, body: Body, as type: Value.Type) async throws -> Value {
        let url = try endpoint(method)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        if let finalURL = response.url {
            guard finalURL.scheme?.lowercased() == "https" else { throw PrivacyError.insecureScheme }
            try validator.validate(finalURL)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if let message = Self.apiErrorMessage(in: data) {
                throw StremioAuthError.api(message)
            }
            throw StremioAuthError.badStatus(http.statusCode)
        }
        let envelope: StremioAPIEnvelope<Value>
        do {
            envelope = try JSONDecoder().decode(StremioAPIEnvelope<Value>.self, from: data)
        } catch {
            throw StremioAuthError.invalidResponse
        }
        if let error = envelope.error {
            throw StremioAuthError.api(Self.message(for: error))
        }
        guard let result = envelope.result else {
            throw StremioAuthError.invalidResponse
        }
        return result
    }

    private static func apiErrorMessage(in data: Data) -> String? {
        guard let error = (try? JSONDecoder().decode(StremioAPIErrorEnvelope.self, from: data))?.error else {
            return nil
        }
        return message(for: error)
    }

    private static func message(for error: StremioAPIErrorBody) -> String {
        let trimmed = error.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Stremio rejected the request." : trimmed
    }
}
