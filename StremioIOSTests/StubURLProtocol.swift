import Foundation
@testable import StremioIOS

final class StubURLProtocol: URLProtocol {
    struct Stub {
        var status: Int
        var body: Data
    }

    private static let lock = NSLock()
    private static var stubs: [String: Stub] = [:]
    private static var requested: [String] = []

    static func reset() {
        lock.lock()
        stubs = [:]
        requested = []
        lock.unlock()
    }

    static func stub(_ url: String, status: Int = 200, json: String) {
        lock.lock()
        stubs[url] = Stub(status: status, body: Data(json.utf8))
        lock.unlock()
    }

    static var requestedURLs: [String] {
        lock.lock()
        defer { lock.unlock() }
        return requested
    }

    private static func lookup(_ url: String) -> Stub? {
        lock.lock()
        defer { lock.unlock() }
        requested.append(url)
        return stubs[url]
    }

    static func makeSession(privacy: PrivacySettings = PrivacySettings()) -> URLSession {
        let configuration = PrivateURLSessionFactory.configuration(for: privacy)
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let stub = Self.lookup(url.absoluteString) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: stub.status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
