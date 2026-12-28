import XCTest
@testable import StremioIOS

final class PrivacyNetworkingTests: XCTestCase {
    private func url(_ string: String) -> URL {
        URL(string: string)!
    }

    func testHTTPRejectedWhenEnforced() {
        let validator = PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: true))
        XCTAssertThrowsError(try validator.validate(url("http://example.com/manifest.json"))) { error in
            XCTAssertEqual(error as? PrivacyError, .insecureScheme)
        }
    }

    func testHTTPAllowedWhenNotEnforced() {
        let validator = PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: false))
        XCTAssertNoThrow(try validator.validate(url("http://example.com/manifest.json")))
        XCTAssertTrue(validator.isAllowed(url("http://192.168.1.10:11470/stream")))
    }

    func testHTTPSAlwaysAllowed() {
        for enforce in [true, false] {
            let validator = PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: enforce))
            XCTAssertNoThrow(try validator.validate(url("https://v3-cinemeta.strem.io/manifest.json")))
        }
    }

    func testMagnetAndFileRejected() {
        for enforce in [true, false] {
            let validator = PrivacyURLValidator(settings: PrivacySettings(enforceHTTPS: enforce, blockP2P: false))
            XCTAssertThrowsError(try validator.validate(url("magnet:?xt=urn:btih:0123456789abcdef"))) { error in
                XCTAssertEqual(error as? PrivacyError, .p2pNotAllowed)
            }
            XCTAssertThrowsError(try validator.validate(url("file:///etc/passwd"))) { error in
                XCTAssertEqual(error as? PrivacyError, .unsupportedScheme)
            }
            XCTAssertThrowsError(try validator.validate(url("ftp://example.com/a"))) { error in
                XCTAssertEqual(error as? PrivacyError, .unsupportedScheme)
            }
        }
    }

    func testStreamValidation() throws {
        let validator = PrivacyURLValidator(settings: PrivacySettings())
        let p2p = StreamSource(infoHash: "0123456789abcdef0123456789abcdef01234567")
        XCTAssertThrowsError(try validator.validate(p2p)) { error in
            XCTAssertEqual(error as? PrivacyError, .p2pNotAllowed)
        }
        let http = StreamSource(url: "http://example.com/a.mp4")
        XCTAssertThrowsError(try validator.validate(http)) { error in
            XCTAssertEqual(error as? PrivacyError, .insecureScheme)
        }
        let https = StreamSource(url: "https://example.com/a.mp4")
        XCTAssertEqual(try validator.validate(https), url("https://example.com/a.mp4"))
        XCTAssertFalse(validator.isAllowed(StreamSource(ytId: "abc")))
    }

    func testProxyDictionaryContents() throws {
        let settings = PrivacySettings(proxyEnabled: true, proxyHost: " 100.64.0.1 ", proxyPort: 1080)
        let dictionary = try XCTUnwrap(PrivateURLSessionFactory.proxyDictionary(for: settings))
        XCTAssertEqual(dictionary["SOCKSEnable"] as? Int, 1)
        XCTAssertEqual(dictionary["SOCKSProxy"] as? String, "100.64.0.1")
        XCTAssertEqual(dictionary["SOCKSPort"] as? Int, 1080)

        let configuration = PrivateURLSessionFactory.configuration(for: settings)
        XCTAssertEqual(configuration.connectionProxyDictionary?["SOCKSProxy"] as? String, "100.64.0.1")
    }

    func testProxyDictionaryNilWhenDisabledOrInvalid() {
        XCTAssertNil(PrivateURLSessionFactory.proxyDictionary(for: PrivacySettings(proxyEnabled: false, proxyHost: "100.64.0.1", proxyPort: 1080)))
        XCTAssertNil(PrivateURLSessionFactory.proxyDictionary(for: PrivacySettings(proxyEnabled: true, proxyHost: "", proxyPort: 1080)))
        XCTAssertNil(PrivateURLSessionFactory.proxyDictionary(for: PrivacySettings(proxyEnabled: true, proxyHost: "100.64.0.1", proxyPort: nil)))
        XCTAssertNil(PrivateURLSessionFactory.proxyDictionary(for: PrivacySettings(proxyEnabled: true, proxyHost: "100.64.0.1", proxyPort: 70000)))
        XCTAssertNil(PrivateURLSessionFactory.configuration(for: PrivacySettings()).connectionProxyDictionary)
    }

    func testEphemeralConfiguration() {
        let configuration = PrivateURLSessionFactory.configuration(for: PrivacySettings(ephemeralSession: true))
        XCTAssertNil(configuration.urlCache)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertEqual(configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertEqual(configuration.timeoutIntervalForRequest, 15)
        XCTAssertEqual(configuration.timeoutIntervalForResource, 60)
        XCTAssertEqual(configuration.httpAdditionalHeaders?["User-Agent"] as? String, "Mozilla/5.0")
    }

    func testNonEphemeralConfigurationDisablesCache() {
        let configuration = PrivateURLSessionFactory.configuration(for: PrivacySettings(ephemeralSession: false))
        XCTAssertNil(configuration.urlCache)
        XCTAssertEqual(configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        let session = PrivateURLSessionFactory.makeSession(settings: PrivacySettings(ephemeralSession: false))
        XCTAssertNil(session.configuration.urlCache)
        session.invalidateAndCancel()
    }
}
