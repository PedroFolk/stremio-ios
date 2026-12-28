import SwiftUI

struct ProfileView: View {
    @Binding var path: [AppRoute]

    @EnvironmentObject var model: AppModel

    @State var showsClearConfirmation = false
    @State var didClearHistory = false

    private var subtitlesBinding: Binding<SubtitlePreference> {
        Binding(
            get: { model.settings.defaultSubtitles },
            set: { model.settings.defaultSubtitles = $0 }
        )
    }

    private var engineBinding: Binding<PlayerEngine> {
        Binding(
            get: { model.settings.playerEngine },
            set: { model.settings.playerEngine = $0 }
        )
    }

    var body: some View {
        List {
            Section {
                header
                    .plainListRow()
            }

            if !model.recentlyWatched.isEmpty {
                Section {
                    ProfileRecentStrip(items: model.recentlyWatched) { progress in
                        path.append(.title(model.catalogItem(for: progress)))
                    }
                    .plainListRow()
                } header: {
                    sectionHeader("Recently Watched")
                }
            }

            Section {
                rulesRow
                    .listRowBackground(Theme.surface)
                Picker("Default Subtitles", selection: subtitlesBinding) {
                    ForEach(SubtitlePreference.allCases) { preference in
                        Text(preference.displayName).tag(preference)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.secondaryText)
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("profile.subtitles")
                Picker("Player Engine", selection: engineBinding) {
                    ForEach(PlayerEngine.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.secondaryText)
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("profile.engine")
            } header: {
                sectionHeader("Playback & Privacy")
            } footer: {
                if !model.settings.playerEngine.isBundled {
                    Text("VLCKit isn't bundled yet — AVPlayer is used for playback.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityIdentifier("profile.engineNote")
                }
            }

            Section {
                Button(role: .destructive) {
                    showsClearConfirmation = true
                } label: {
                    if didClearHistory, model.recentlyWatched.isEmpty {
                        Label("Local watch history cleared", systemImage: "checkmark")
                            .foregroundStyle(Theme.safe)
                    } else {
                        Text("Clear Local Watch History")
                            .foregroundStyle(.red)
                    }
                }
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("profile.clearHistory")
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, Theme.dockClearance, for: .scrollContent)
        .background(Theme.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.view")
        .toolbar(.hidden, for: .navigationBar)
        .alert("Clear Local Watch History?", isPresented: $showsClearConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                model.clearWatchHistory()
                didClearHistory = true
            }
        } message: {
            Text("Progress and recently watched titles stored on this device will be removed.")
        }
        .onAppear {
            model.refreshProgress()
            model.refreshLibrary()
        }
        .task {
            await model.syncStremioLibrary()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Profile")
                .font(.largeTitle.bold())
                .foregroundStyle(.white)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            ProfileIdentityCard(identity: model.profileIdentity)
            ProfileStatsRow(stats: model.profileStats)
        }
        .padding(.bottom, 6)
    }

    private var rulesRow: some View {
        let isSafe = model.settings.privacySettings.isPrivacySafe
        return Button {
            path.append(.rules)
        } label: {
            HStack {
                Text("Rules, Privacy & Add-ons")
                    .foregroundStyle(.white)
                Spacer(minLength: 12)
                Text(isSafe ? "Protected ›" : "Check ›")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSafe ? Theme.safe : Theme.warning)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSafe ? "Rules, Privacy and Add-ons, protected" : "Rules, Privacy and Add-ons, check settings")
        .accessibilityIdentifier("profile.rules")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(Theme.secondaryText)
    }
}

struct ProfileIdentityCard: View {
    let identity: ProfileIdentity

    var body: some View {
        HStack(spacing: 13) {
            Text(identity.initials)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0x2A2E3B), Color(hex: 0x161820)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Circle()
                )
                .overlay {
                    Circle().stroke(Color.white.opacity(0.14), lineWidth: 1)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(identity.name)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(identity.subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profile.identity")
    }
}

struct ProfileStatsRow: View {
    let stats: ProfileStats

    var body: some View {
        HStack(spacing: 8) {
            tile(value: stats.watched, caption: "Watched", identifier: "profile.stats.watched")
            tile(value: stats.inProgress, caption: "In Progress", identifier: "profile.stats.inProgress")
            tile(value: stats.saved, caption: "Saved", identifier: "profile.stats.saved")
        }
    }

    private func tile(value: Int, caption: String, identifier: String) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.title3.bold())
                .foregroundStyle(.white)
                .monospacedDigit()
            Text(caption)
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .padding(.horizontal, 8)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

struct ProfileRecentStrip: View {
    let items: [WatchProgress]
    let onSelect: (WatchProgress) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(items) { progress in
                    Button {
                        onSelect(progress)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ArtworkView(
                                url: progress.posterURL,
                                seed: progress.id,
                                title: progress.posterURL == nil ? progress.name : nil,
                                titleFont: .caption2.weight(.semibold)
                            )
                            .frame(width: 84, height: 126)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(Theme.hairline, lineWidth: 1)
                            }
                            Text(progress.name)
                                .font(.caption2)
                                .foregroundStyle(Color(hex: 0xD1D1D6))
                                .lineLimit(1)
                        }
                        .frame(width: 84, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(progress.name)
                    .accessibilityIdentifier("profile.recent.\(progress.id)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile.recent")
    }
}

private extension View {
    func plainListRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

#Preview {
    let model = AppModel.preview()
    return NavigationStack {
        ProfileView(path: .constant([]))
    }
    .environmentObject(model)
}
