import SwiftUI

struct RulesSettingsView: View {
    @ObservedObject var settings: SettingsStore

    @EnvironmentObject var model: AppModel

    @State var languagesText = ""

    var body: some View {
        Form {
            Section {
                PrivacyBanner(privacy: settings.privacySettings)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                ForEach(SmartPlayPreset.allCases) { preset in
                    PresetRow(preset: preset, isSelected: settings.smartPlayRules.preset == preset) {
                        settings.smartPlayRules.preset = preset
                    }
                }
                HStack {
                    Text("Preferred languages")
                        .foregroundStyle(.white)
                    Spacer(minLength: 12)
                    TextField("pt-BR, en", text: $languagesText)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.secondaryText)
                        .onSubmit(commitLanguages)
                        .accessibilityIdentifier("settings.languages")
                }
            } header: {
                Text("Smart Play Rule")
            } footer: {
                Text("Languages are matched in order, e.g. pt-BR, en.")
            }
            .listRowBackground(Theme.surface)

            NetworkPrivacySection(
                privacy: $settings.privacySettings,
                credentials: settings.proxyCredentials,
                onCredentialsChange: { try settings.setProxyCredentials($0) }
            )
            .listRowBackground(Theme.surface)

            StremioAccountSection(account: model.account)
                .listRowBackground(Theme.surface)

            AddonManagerSection(settings: settings)
                .listRowBackground(Theme.surface)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.canvas)
        .accessibilityIdentifier("settings.form")
        .navigationTitle("Rules & Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Theme.canvas, for: .navigationBar)
        .onAppear {
            languagesText = settings.smartPlayRules.preferredLanguages.joined(separator: ", ")
        }
        .onDisappear(perform: commitLanguages)
    }

    private func commitLanguages() {
        let parsed = languagesText
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map { String($0) }
            .filter { !$0.isEmpty }
        let languages = parsed.isEmpty ? SmartPlayRules.defaultLanguages : parsed
        if languages != settings.smartPlayRules.preferredLanguages {
            settings.smartPlayRules.preferredLanguages = languages
        }
        languagesText = languages.joined(separator: ", ")
    }
}

struct PrivacyBanner: View {
    let privacy: PrivacySettings

    private var tint: Color {
        privacy.isPrivacySafe ? Theme.safe : Theme.warning
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: privacy.isPrivacySafe ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                .font(.headline)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(privacy.bannerText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(tint.opacity(0.35), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(privacy.bannerText)
        .accessibilityIdentifier("settings.privacyBanner")
    }
}

struct PresetRow: View {
    let preset: SmartPlayPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.displayName)
                        .foregroundStyle(.white)
                    Text(preset.summary)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.safe)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("settings.preset.\(preset.rawValue)")
    }
}

extension SmartPlayPreset {
    var summary: String {
        switch self {
        case .balanced: return "Best cached 4K / 1080p under 15 GB"
        case .fastLight: return "Smallest cached 1080p for cellular"
        case .maxQuality: return "Highest bitrate 4K DV / Remux"
        }
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack {
        RulesSettingsView(settings: model.settings)
    }
    .environmentObject(model)
}
