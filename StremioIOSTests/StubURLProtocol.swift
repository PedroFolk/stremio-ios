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
    private static var recorded: [RecordedRequest] = []

    struct RecordedRequest {
        var url: String
        var method: String?
        var headers: [String: String]
        var body: Data?
    }

    static func reset() {
        lock.lock()
        stubs = [:]
        requested = []
        recorded = []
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

    static var recordedRequests: [RecordedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private static func record(_ request: URLRequest) {
        let entry = RecordedRequest(
            url: request.url?.absoluteString ?? "",
            method: request.httpMethod,
            headers: request.allHTTPHeaderFields ?? [:],
            body: bodyData(of: request)
        )
        lock.lock()
        recorded.append(entry)
        lock.unlock()
    }

    private static func bodyData(of request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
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
        Self.record(request)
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
