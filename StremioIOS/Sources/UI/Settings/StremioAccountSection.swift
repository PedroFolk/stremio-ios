import SwiftUI

struct StremioAccountSection: View {
    @ObservedObject var account: StremioAccountManager

    @EnvironmentObject var model: AppModel
    @State var email = ""
    @State var password = ""

    private var canSignIn: Bool {
        !account.isBusy && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    var body: some View {
        Section {
            if account.isSignedIn {
                signedInContent
            } else {
                signedOutContent
            }
            if account.isBusy {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text(account.isSignedIn ? "Syncing add-ons…" : "Signing in…")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                .accessibilityIdentifier("account.progress")
            }
            if let statusMessage = account.statusMessage {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(Theme.safe)
                    .accessibilityIdentifier("account.status")
            }
            if let errorMessage = account.errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
                    .accessibilityIdentifier("account.error")
            }
        } header: {
            Text("Stremio Account")
        } footer: {
            Text("Signing in imports your HTTPS add-ons. Your session is stored only in the Keychain; signing out keeps imported add-ons.")
        }
    }

    @ViewBuilder
    private var signedInContent: some View {
        HStack {
            Text("Signed in as")
                .foregroundStyle(.white)
            Spacer(minLength: 12)
            Text(account.email ?? "")
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("account.signedInEmail")
        }
        Button("Sync Add-ons", action: sync)
            .disabled(account.isBusy)
            .accessibilityIdentifier("account.sync")
        Button("Sign Out", role: .destructive, action: signOut)
            .disabled(account.isBusy)
            .accessibilityIdentifier("account.signOut")
    }

    @ViewBuilder
    private var signedOutContent: some View {
        TextField("Email", text: $email)
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .foregroundStyle(.white)
            .accessibilityIdentifier("account.email")
        SecureField("Password", text: $password)
            .textContentType(.password)
            .submitLabel(.go)
            .onSubmit(signIn)
            .foregroundStyle(.white)
            .accessibilityIdentifier("account.password")
        Button("Sign In", action: signIn)
            .disabled(!canSignIn)
            .accessibilityIdentifier("account.signIn")
    }

    private func signIn() {
        guard canSignIn else { return }
        let submittedEmail = email
        let submittedPassword = password
        Task {
            if await model.signInToStremio(email: submittedEmail, password: submittedPassword) {
                email = ""
            }
            password = ""
        }
    }

    private func sync() {
        Task { await model.syncStremioAddons() }
    }

    private func signOut() {
        model.signOutOfStremio()
    }
}
