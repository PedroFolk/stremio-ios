import SwiftUI

struct AddonManagerSection: View {
    @ObservedObject var settings: SettingsStore

    @EnvironmentObject var model: AppModel
    @State var manifestURL = ""
    @State var isAdding = false
    @State var errorMessage: String?

    private var canAdd: Bool {
        !isAdding && !manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Section {
            if settings.addons.isEmpty {
                Text("No add-ons yet. Add one by its manifest URL.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(settings.addons) { addon in
                Toggle(isOn: enabledBinding(for: addon)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(addon.displayName)
                            .foregroundStyle(.white)
                        Text(URL(string: addon.manifestURL)?.host ?? addon.manifestURL)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .tint(Theme.safe)
                .accessibilityIdentifier("settings.addon.\(addon.displayName)")
            }
            .onDelete(perform: remove)

            HStack(spacing: 10) {
                TextField("https://…/manifest.json", text: $manifestURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(add)
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("settings.addonURL")
                if isAdding {
                    ProgressView()
                        .tint(.white)
                } else {
                    Button("Add", action: add)
                        .buttonStyle(.borderless)
                        .disabled(!canAdd)
                        .accessibilityIdentifier("settings.addAddon")
                }
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
                    .accessibilityIdentifier("settings.addonError")
            }
        } header: {
            Text("Stremio Add-ons")
        } footer: {
            Text("Add-on URLs can contain private tokens, so they are stored in the Keychain. Swipe to remove.")
        }
    }

    private func enabledBinding(for addon: AddonConfig) -> Binding<Bool> {
        Binding(
            get: { settings.addons.first { $0.id == addon.id }?.isEnabled ?? addon.isEnabled },
            set: { enabled in
                do {
                    try settings.setAddon(id: addon.id, enabled: enabled)
                    errorMessage = nil
                } catch {
                    errorMessage = "Couldn't save the add-on change."
                }
            }
        )
    }

    private func remove(at offsets: IndexSet) {
        let ids = offsets.compactMap { settings.addons.indices.contains($0) ? settings.addons[$0].id : nil }
        do {
            for id in ids {
                try settings.removeAddon(id: id)
            }
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't remove the add-on."
        }
    }

    private func add() {
        guard canAdd else { return }
        let raw = manifestURL
        isAdding = true
        errorMessage = nil
        Task {
            do {
                try await model.addAddon(rawURL: raw)
                manifestURL = ""
            } catch {
                errorMessage = Self.message(for: error)
            }
            isAdding = false
        }
    }

    private static func message(for error: Error) -> String {
        if let privacy = error as? PrivacyError {
            return privacy.localizedDescription
        }
        if let client = error as? AddonClientError {
            return client.localizedDescription
        }
        if error is DecodingError {
            return "That URL did not return a valid Stremio add-on manifest."
        }
        return "Couldn't add the add-on. Check the URL and your connection."
    }
}
