import Foundation

struct StremioAPIErrorBody: Decodable, Equatable {
    var message: String?
    var code: Int?

    enum CodingKeys: String, CodingKey {
        case message, code
    }

    init(message: String?, code: Int? = nil) {
        self.message = message
        self.code = code
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(String.self) {
            message = value
            code = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = container.lossyString(forKey: .message)
        code = container.lossyInt(forKey: .code)
    }
}

struct StremioAPIEnvelope<Value: Decodable>: Decodable {
    var result: Value?
    var error: StremioAPIErrorBody?

    enum CodingKeys: String, CodingKey {
        case result, error
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        error = container.lossy(StremioAPIErrorBody.self, forKey: .error)
        if error == nil {
            result = try container.decodeIfPresent(Value.self, forKey: .result)
        } else {
            result = container.lossy(Value.self, forKey: .result)
        }
    }
}

struct StremioAPIErrorEnvelope: Decodable {
    var error: StremioAPIErrorBody?

    enum CodingKeys: String, CodingKey {
        case error
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        error = container.lossy(StremioAPIErrorBody.self, forKey: .error)
    }
}

struct StremioLoginResult: Decodable {
    var authKey: String?
    var email: String?

    enum CodingKeys: String, CodingKey {
        case authKey, user
    }

    private enum UserKeys: String, CodingKey {
        case email
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        authKey = container.lossyString(forKey: .authKey)
        if let user = try? container.nestedContainer(keyedBy: UserKeys.self, forKey: .user) {
            email = user.lossyString(forKey: .email)
        } else {
            email = nil
        }
    }
}

struct StremioRemoteAddon: Decodable, Hashable {
    var transportUrl: String
    var manifest: AddonManifest?

    enum CodingKeys: String, CodingKey {
        case transportUrl, manifest
    }

    init(transportUrl: String, manifest: AddonManifest? = nil) {
        self.transportUrl = transportUrl
        self.manifest = manifest
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        transportUrl = try container.decode(String.self, forKey: .transportUrl)
        manifest = container.lossy(AddonManifest.self, forKey: .manifest)
    }
}

struct StremioAddonCollectionResult: Decodable {
    var addons: [StremioRemoteAddon]

    enum CodingKeys: String, CodingKey {
        case addons
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        addons = container.lossyArray(StremioRemoteAddon.self, forKey: .addons) ?? []
    }
}

struct StremioLoginRequest: Encodable {
    var email: String
    var password: String

    enum CodingKeys: String, CodingKey {
        case authKey, email, password
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeNil(forKey: .authKey)
        try container.encode(email, forKey: .email)
        try container.encode(password, forKey: .password)
    }
}

struct StremioAddonCollectionRequest: Encodable {
    var authKey: String
    var update: Bool = true
}
