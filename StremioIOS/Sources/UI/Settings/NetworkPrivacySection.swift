import SwiftUI

struct NetworkPrivacySection: View {
    @Binding var privacy: PrivacySettings
    /// Currently stored SOCKS5 credentials (from the keychain via SettingsStore).
    var credentials: ProxyCredentials? = nil
    /// Persists SOCKS5 credentials. When nil, the username/password fields are hidden.
    var onCredentialsChange: ((ProxyCredentials?) throws -> Void)? = nil

    @State var proxyUsername = ""
    @State var proxyPassword = ""
    @State var didLoadCredentials = false
    @State var credentialsError: String?

    private var portText: Binding<String> {
        Binding(
            get: { privacy.proxyPort.map { String($0) } ?? "" },
            set: { newValue in
                let digits = String(newValue.filter(\.isNumber).prefix(5))
                privacy.proxyPort = Int(digits)
            }
        )
    }

    var body: some View {
        Section {
            SettingToggle(
                title: "HTTPS-Only (Strict ATS)",
                subtitle: "Block plain HTTP add-ons and sources.",
                isOn: $privacy.enforceHTTPS,
                identifier: "settings.httpsOnly"
            )
            SettingToggle(
                title: "Zero-P2P Kill Switch",
                subtitle: "Never use torrent or magnet sources.",
                isOn: $privacy.blockP2P,
                identifier: "settings.zeroP2P"
            )
            SettingToggle(
                title: "No-Trace Session",
                subtitle: "Ephemeral networking: no cookies, cache or credentials.",
                isOn: $privacy.ephemeralSession,
                identifier: "settings.ephemeral"
            )
            SettingToggle(
                title: "Face ID Lock",
                subtitle: "Lock the app on launch and when it goes to the background.",
                isOn: $privacy.faceIDLock,
                identifier: "settings.faceID"
            )
            SettingToggle(
                title: "SOCKS5 / Tailscale Proxy",
                subtitle: proxySubtitle,
                isOn: $privacy.proxyEnabled,
                identifier: "settings.proxy"
            )
            HStack {
                Text("Host")
                    .foregroundStyle(.white)
                Spacer(minLength: 12)
                TextField("100.64.0.1", text: $privacy.proxyHost)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityIdentifier("settings.proxyHost")
            }
            .disabled(!privacy.proxyEnabled)
            .opacity(privacy.proxyEnabled ? 1 : 0.5)
            HStack {
                Text("Port")
                    .foregroundStyle(.white)
                Spacer(minLength: 12)
                TextField("1080", text: portText)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numberPad)
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityIdentifier("settings.proxyPort")
            }
            .disabled(!privacy.proxyEnabled)
            .opacity(privacy.proxyEnabled ? 1 : 0.5)
            if privacy.proxyEnabled, onCredentialsChange != nil {
                proxyCredentialFields
            }
        } header: {
            Text("Network Privacy")
        } footer: {
            Text("Video playback always requires HTTPS on iOS; turning off HTTPS-Only only relaxes add-on filtering.")
        }
    }

    @ViewBuilder
    private var proxyCredentialFields: some View {
        HStack {
            Text("Username")
                .foregroundStyle(.white)
            Spacer(minLength: 12)
            TextField("Optional", text: $proxyUsername)
                .multilineTextAlignment(.trailing)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(Theme.secondaryText)
                .submitLabel(.done)
                .onSubmit(persistCredentials)
                .accessibilityIdentifier("settings.proxyUsername")
        }
        HStack {
            Text("Password")
                .foregroundStyle(.white)
            Spacer(minLength: 12)
            SecureField("Optional", text: $proxyPassword)
                .multilineTextAlignment(.trailing)
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(Theme.secondaryText)
                .submitLabel(.done)
                .onSubmit(persistCredentials)
                .accessibilityIdentifier("settings.proxyPassword")
        }
        .onAppear(perform: loadCredentialsIfNeeded)
        .onChange(of: proxyUsername) { _, _ in persistCredentials() }
        .onChange(of: proxyPassword) { _, _ in persistCredentials() }
        if let credentialsError {
            Text(credentialsError)
                .font(.footnote)
                .foregroundStyle(Theme.warning)
                .accessibilityIdentifier("settings.proxyCredentialsError")
        }
    }

    private func loadCredentialsIfNeeded() {
        guard !didLoadCredentials else { return }
        didLoadCredentials = true
        proxyUsername = credentials?.username ?? ""
        proxyPassword = credentials?.password ?? ""
    }

    private func persistCredentials() {
        guard didLoadCredentials, let onCredentialsChange else { return }
        let updated = ProxyCredentials(username: proxyUsername, password: proxyPassword)
        guard updated != (credentials ?? ProxyCredentials(username: "", password: "")) else { return }
        do {
            try onCredentialsChange(updated.isEmpty ? nil : updated)
            credentialsError = nil
        } catch {
            credentialsError = "Couldn't save proxy credentials to the keychain."
        }
    }

    private var proxySubtitle: String {
        guard privacy.proxyEnabled else { return "Route add-on traffic through a SOCKS5 proxy." }
        return privacy.hasValidProxy ? "Active for add-on requests." : "Enter a host and a port between 1 and 65535."
    }
}

struct SettingToggle: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    let identifier: String

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .tint(Theme.safe)
        .accessibilityIdentifier(identifier)
    }
}
