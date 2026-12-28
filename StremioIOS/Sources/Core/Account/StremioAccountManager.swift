import Combine
import Foundation

@MainActor
final class StremioAccountManager: ObservableObject {
    @Published private(set) var email: String?
    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var statusMessage: String?

    /// Changes whenever the signed-in session changes (sign-in or sign-out), so work queued
    /// for one account can detect it is stale before touching another.
    private(set) var sessionGeneration = 0

    private var authKey: String? {
        didSet {
            if authKey != oldValue {
                sessionGeneration += 1
            }
        }
    }
    private let store: StremioAccountStore
    private let settings: SettingsStore
    private let makeClient: () -> StremioAuthClient

    init(store: StremioAccountStore, settings: SettingsStore, makeClient: @escaping () -> StremioAuthClient) {
        self.store = store
        self.settings = settings
        self.makeClient = makeClient
        if let credentials = store.load() {
            authKey = credentials.authKey
            email = credentials.email
        }
    }

    var isSignedIn: Bool {
        authKey != nil
    }

    @discardableResult
    func signIn(email: String, password: String) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }
        let client = makeClient()
        let session: StremioAccountSession
        do {
            session = try await client.login(email: email, password: password)
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
        do {
            try store.save(StremioAccountCredentials(session: session))
        } catch {
            errorMessage = "Couldn't save your Stremio session to the Keychain."
            return false
        }
        authKey = session.authKey
        self.email = session.email
        await importAddons(client: client, authKey: session.authKey)
        return true
    }

    @discardableResult
    func syncAddons() async -> Bool {
        guard !isBusy else { return false }
        guard let authKey else {
            errorMessage = StremioAuthError.notSignedIn.localizedDescription
            return false
        }
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }
        return await importAddons(client: makeClient(), authKey: authKey)
    }

    /// The account's cloud `libraryItem` collection. The auth key never leaves this type.
    func fetchLibraryItems() async throws -> [StremioLibraryItem] {
        guard let authKey else { throw StremioAuthError.notSignedIn }
        return try await makeClient().libraryItems(authKey: authKey)
    }

    func pushLibraryItems(_ items: [StremioLibraryItem]) async throws {
        guard !items.isEmpty else { return }
        guard let authKey else { throw StremioAuthError.notSignedIn }
        try await makeClient().putLibraryItems(items, authKey: authKey)
    }

    func signOut() {
        authKey = nil
        email = nil
        statusMessage = nil
        do {
            try store.clear()
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't remove your Stremio session from the Keychain."
        }
    }

    @discardableResult
    private func importAddons(client: StremioAuthClient, authKey: String) async -> Bool {
        do {
            let remote = try await client.addonCollection(authKey: authKey)
            let result = StremioAddonImporter.merge(existing: settings.addons, remote: remote)
            if result.addons != settings.addons {
                try settings.setAddons(result.addons)
            }
            statusMessage = Self.summary(for: result)
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    static func summary(for result: StremioAddonMergeResult) -> String {
        var text: String
        switch result.importedCount {
        case 0: text = "Add-ons are up to date."
        case 1: text = "Imported 1 add-on."
        default: text = "Imported \(result.importedCount) add-ons."
        }
        if result.skippedCount > 0 {
            text += " Skipped \(result.skippedCount) non-HTTPS add-on\(result.skippedCount == 1 ? "" : "s")."
        }
        return text
    }

    static func message(for error: Error) -> String {
        if let auth = error as? StremioAuthError {
            return auth.localizedDescription
        }
        if let privacy = error as? PrivacyError {
            return privacy.localizedDescription
        }
        if error is URLError {
            return "Couldn't reach Stremio. Check your connection."
        }
        if error is KeychainError {
            return "Couldn't save the imported add-ons to the Keychain."
        }
        return "Something went wrong talking to Stremio."
    }
}
