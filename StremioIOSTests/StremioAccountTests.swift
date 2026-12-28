import XCTest
@testable import StremioIOS

final class StremioAccountTests: XCTestCase {
    private let loginURL = "https://api.strem.io/api/login"
    private let collectionURL = "https://api.strem.io/api/addonCollectionGet"

    private var client: StremioAuthClient!

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
        client = makeClient()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        client = nil
        super.tearDown()
    }

    private func makeClient() -> StremioAuthClient {
        StremioAuthClient(
            session: StubURLProtocol.makeSession(),
            validator: PrivacyURLValidator(settings: PrivacySettings())
        )
    }

    private func jsonObject(_ data: Data?) throws -> [String: Any] {
        let data = try XCTUnwrap(data)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private var collectionJSON: String {
        """
        {"result": {"addons": [
          {"transportUrl": "https://v3-cinemeta.strem.io/manifest.json", "manifest": {"id": "com.linvo.cinemeta", "version": "3.0.13", "name": "Cinemeta", "resources": ["catalog", "meta"], "types": ["movie", "series"]}},
          {"transportUrl": "stremio://torrentio.test/token/", "manifest": {"name": "Missing id"}},
          {"transportUrl": "http://insecure.test/manifest.json", "manifest": {"id": "insecure", "name": "Insecure"}},
          {"manifest": {"id": "no.transport", "name": "No transport"}},
          {"transportUrl": "https://opensubtitles.test/manifest.json", "manifest": {"id": "org.subs", "name": "Subs", "catalogs": [{"type": "movie"}]}, "flags": {"official": true}}
        ], "lastModified": "2026-01-01T00:00:00.000Z"}}
        """
    }

    func testLoginSendsExpectedBodyAndParsesSession() async throws {
        StubURLProtocol.stub(loginURL, json: """
        {"result": {"authKey": "auth-123", "user": {"_id": "u1", "email": "Viewer@Example.com"}}}
        """)

        let session = try await client.login(email: "  viewer@example.com ", password: "hunter2")

        XCTAssertEqual(session, StremioAccountSession(authKey: "auth-123", email: "Viewer@Example.com"))
        let request = try XCTUnwrap(StubURLProtocol.recordedRequests.last)
        XCTAssertEqual(request.url, loginURL)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.headers["Content-Type"], "application/json")
        let body = try jsonObject(request.body)
        XCTAssertTrue(body["authKey"] is NSNull)
        XCTAssertEqual(body["email"] as? String, "viewer@example.com")
        XCTAssertEqual(body["password"] as? String, "hunter2")
    }

    func testLoginSurfacesAPIErrorMessage() async {
        StubURLProtocol.stub(loginURL, json: #"{"error": {"message": "Wrong passphrase", "code": 2}}"#)
        do {
            _ = try await client.login(email: "viewer@example.com", password: "bad")
            XCTFail("Expected login to fail")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .api("Wrong passphrase"))
            XCTAssertEqual(error.localizedDescription, "Wrong passphrase")
        }
    }

    func testLoginHandlesErrorStatusAndMissingAuthKey() async {
        StubURLProtocol.stub(loginURL, status: 500, json: "oops")
        do {
            _ = try await client.login(email: "viewer@example.com", password: "pw")
            XCTFail("Expected login to fail")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .badStatus(500))
        }

        StubURLProtocol.stub(loginURL, status: 401, json: #"{"error": {"message": "User not found"}}"#)
        do {
            _ = try await client.login(email: "viewer@example.com", password: "pw")
            XCTFail("Expected login to fail")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .api("User not found"))
        }

        StubURLProtocol.stub(loginURL, json: #"{"result": {"user": {"email": "viewer@example.com"}}}"#)
        do {
            _ = try await client.login(email: "viewer@example.com", password: "pw")
            XCTFail("Expected login to fail")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .invalidResponse)
        }
    }

    func testLoginRequiresCredentialsWithoutNetwork() async {
        do {
            _ = try await client.login(email: " ", password: "pw")
            XCTFail("Expected login to fail")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .missingCredentials)
        }
        XCTAssertTrue(StubURLProtocol.recordedRequests.isEmpty)
    }

    func testAddonCollectionParsesLeniently() async throws {
        StubURLProtocol.stub(collectionURL, json: collectionJSON)

        let addons = try await client.addonCollection(authKey: "auth-123")

        XCTAssertEqual(addons.map(\.transportUrl), [
            "https://v3-cinemeta.strem.io/manifest.json",
            "stremio://torrentio.test/token/",
            "http://insecure.test/manifest.json",
            "https://opensubtitles.test/manifest.json"
        ])
        XCTAssertEqual(addons[0].manifest?.name, "Cinemeta")
        XCTAssertNil(addons[1].manifest)
        XCTAssertEqual(addons[3].manifest?.id, "org.subs")
        XCTAssertTrue(addons[3].manifest?.catalogs.isEmpty ?? false)

        let request = try XCTUnwrap(StubURLProtocol.recordedRequests.last)
        XCTAssertEqual(request.method, "POST")
        let body = try jsonObject(request.body)
        XCTAssertEqual(body["authKey"] as? String, "auth-123")
        XCTAssertEqual(body["update"] as? Bool, true)
    }

    func testAddonCollectionErrorAndEmptyResult() async throws {
        StubURLProtocol.stub(collectionURL, json: #"{"error": {"message": "Session does not exist"}}"#)
        do {
            _ = try await client.addonCollection(authKey: "expired")
            XCTFail("Expected collection fetch to fail")
        } catch {
            XCTAssertEqual(error as? StremioAuthError, .api("Session does not exist"))
        }

        StubURLProtocol.stub(collectionURL, json: #"{"result": {}}"#)
        let empty = try await client.addonCollection(authKey: "auth-123")
        XCTAssertTrue(empty.isEmpty)
    }

    func testCredentialsPersistInSecureStore() throws {
        let secure = InMemorySecureStore()
        let store = StremioAccountStore(secureStore: secure)
        XCTAssertNil(store.load())

        let credentials = StremioAccountCredentials(authKey: "auth-123", email: "viewer@example.com")
        try store.save(credentials)
        XCTAssertEqual(StremioAccountStore(secureStore: secure).load(), credentials)
        XCTAssertEqual(secure.keys, [StremioAccountStore.account])
        XCTAssertFalse(String(describing: credentials).contains("auth-123"))

        try store.clear()
        XCTAssertNil(store.load())
        XCTAssertTrue(secure.keys.isEmpty)
    }

    func testMergeDeduplicatesSkipsHTTPAndKeepsExistingAddons() {
        let local = AddonConfig(manifestURL: "https://local.test/manifest.json", isEnabled: true, name: "Local")
        let disabledCinemeta = AddonConfig(manifestURL: "https://V3-Cinemeta.strem.io/manifest.json", isEnabled: false, name: "Cinemeta")
        let manifest = AddonManifest(id: "org.subs", name: "Subs")
        let remote = [
            StremioRemoteAddon(transportUrl: "https://v3-cinemeta.strem.io/manifest.json"),
            StremioRemoteAddon(transportUrl: "stremio://torrentio.test/token/"),
            StremioRemoteAddon(transportUrl: "https://torrentio.test/token/manifest.json"),
            StremioRemoteAddon(transportUrl: "http://insecure.test/manifest.json"),
            StremioRemoteAddon(transportUrl: "ftp://odd.test/manifest.json"),
            StremioRemoteAddon(transportUrl: "https://subs.test", manifest: manifest)
        ]

        let result = StremioAddonImporter.merge(existing: [local, disabledCinemeta], remote: remote)

        XCTAssertEqual(result.addons.map(\.manifestURL), [
            "https://local.test/manifest.json",
            "https://V3-Cinemeta.strem.io/manifest.json",
            "https://torrentio.test/token/manifest.json",
            "https://subs.test/manifest.json"
        ])
        XCTAssertEqual(result.addons[0], local)
        XCTAssertFalse(result.addons[1].isEnabled)
        XCTAssertTrue(result.addons[2].isEnabled)
        XCTAssertEqual(result.addons[3].displayName, "Subs")
        XCTAssertEqual(result.importedCount, 2)
        XCTAssertEqual(result.skippedCount, 2)

        let again = StremioAddonImporter.merge(existing: result.addons, remote: remote)
        XCTAssertEqual(again.addons, result.addons)
        XCTAssertEqual(again.importedCount, 0)
    }

    @MainActor
    func testManagerSignInImportsRestoresAndSignOutKeepsAddons() async throws {
        let suiteName = "account-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let secure = InMemorySecureStore()
        let settings = SettingsStore(defaults: defaults, secureStore: secure)
        try settings.addAddon(AddonConfig(manifestURL: "https://local.test/manifest.json", isEnabled: false))
        StubURLProtocol.stub(loginURL, json: #"{"result": {"authKey": "auth-123", "user": {"email": "viewer@example.com"}}}"#)
        StubURLProtocol.stub(collectionURL, json: collectionJSON)

        let manager = StremioAccountManager(
            store: StremioAccountStore(secureStore: secure),
            settings: settings,
            makeClient: { [unowned self] in self.makeClient() }
        )
        XCTAssertFalse(manager.isSignedIn)

        let signedIn = await manager.signIn(email: "viewer@example.com", password: "hunter2")
        XCTAssertTrue(signedIn)
        XCTAssertTrue(manager.isSignedIn)
        XCTAssertEqual(manager.email, "viewer@example.com")
        XCTAssertNil(manager.errorMessage)
        XCTAssertEqual(settings.addons.map(\.manifestURL), [
            "https://local.test/manifest.json",
            "https://v3-cinemeta.strem.io/manifest.json",
            "https://torrentio.test/token/manifest.json",
            "https://opensubtitles.test/manifest.json"
        ])
        XCTAssertFalse(settings.addons[0].isEnabled)

        let restored = StremioAccountManager(
            store: StremioAccountStore(secureStore: secure),
            settings: settings,
            makeClient: { [unowned self] in self.makeClient() }
        )
        XCTAssertTrue(restored.isSignedIn)
        XCTAssertEqual(restored.email, "viewer@example.com")
        let synced = await restored.syncAddons()
        XCTAssertTrue(synced)
        XCTAssertEqual(settings.addons.count, 4)

        restored.signOut()
        XCTAssertFalse(restored.isSignedIn)
        XCTAssertNil(StremioAccountStore(secureStore: secure).load())
        XCTAssertEqual(settings.addons.count, 4)
    }

    @MainActor
    func testManagerSignInFailureShowsErrorAndStaysSignedOut() async {
        let secure = InMemorySecureStore()
        let settings = SettingsStore(defaults: UserDefaults(suiteName: "account-fail-\(UUID().uuidString)") ?? .standard, secureStore: secure)
        StubURLProtocol.stub(loginURL, json: #"{"error": {"message": "Wrong passphrase"}}"#)
        let manager = StremioAccountManager(
            store: StremioAccountStore(secureStore: secure),
            settings: settings,
            makeClient: { [unowned self] in self.makeClient() }
        )

        let signedIn = await manager.signIn(email: "viewer@example.com", password: "bad")

        XCTAssertFalse(signedIn)
        XCTAssertFalse(manager.isSignedIn)
        XCTAssertEqual(manager.errorMessage, "Wrong passphrase")
        XCTAssertNil(StremioAccountStore(secureStore: secure).load())
        XCTAssertFalse(manager.isBusy)
    }
}
