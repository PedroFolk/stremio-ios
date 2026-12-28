import SwiftUI

enum TrackPickerKind: Hashable {
    case audio
    case subtitles

    var title: String {
        switch self {
        case .audio: return "Audio track"
        case .subtitles: return "Subtitles"
        }
    }

    var systemImage: String {
        switch self {
        case .audio: return "speaker.wave.2.fill"
        case .subtitles: return "captions.bubble.fill"
        }
    }

    var identifier: String {
        switch self {
        case .audio: return "player.vlc.audio"
        case .subtitles: return "player.vlc.subtitles"
        }
    }
}

/// In-player track list: a bounded-height scrolling panel (so dozens of tracks scroll smoothly)
/// over a dimmed backdrop that dismisses on tap. It sits above the player's tap-to-toggle layer,
/// so taps here never reach it.
struct TrackPickerOverlay: View {
    let title: String
    let tracks: [VLCTrack]
    let selected: Int32
    let identifier: String
    let onSelect: (Int32) -> Void
    let onDismiss: () -> Void

    static let rowHeight: CGFloat = 44
    static let headerHeight: CGFloat = 48
    static let panelWidth: CGFloat = 340
    static let edgePadding: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topTrailing) {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)
                    .accessibilityHidden(true)
                panel(availableHeight: proxy.size.height)
                    .padding(.top, Self.edgePadding)
                    .padding(.trailing, 20)
            }
        }
        .accessibilityAction(.escape, onDismiss)
    }

    private func panel(availableHeight: CGFloat) -> some View {
        let maxListHeight = max(availableHeight - Self.headerHeight - Self.edgePadding * 2, Self.rowHeight * 2)
        let listHeight = min(CGFloat(tracks.count) * Self.rowHeight, maxListHeight)
        return VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("\(identifier).close")
            }
            .padding(.horizontal, 16)
            .frame(height: Self.headerHeight)
            Divider()
                .overlay(Color.white.opacity(0.15))
            ScrollViewReader { reader in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(tracks) { track in
                            row(track)
                                .id(track.id)
                        }
                    }
                }
                .scrollIndicators(.visible)
                .frame(height: listHeight)
                .onAppear {
                    reader.scrollTo(selected, anchor: .center)
                }
            }
        }
        .frame(width: Self.panelWidth)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(identifier).picker")
    }

    private func row(_ track: VLCTrack) -> some View {
        let isSelected = track.id == selected
        return Button {
            onSelect(track.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
                Text(track.name)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: Self.rowHeight)
            .background(isSelected ? Color.white.opacity(0.12) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("\(identifier).track.\(track.id)")
    }
}
