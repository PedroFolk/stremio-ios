import SwiftUI

struct GlassTabDock: View {
    @Binding var selection: AppTab
    var onReselect: (AppTab) -> Void = { _ in }

    @Namespace var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    if selection == tab {
                        onReselect(tab)
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                            selection = tab
                        }
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 17, weight: .semibold))
                        Text(tab.title)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selection == tab ? Color.white : Theme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50)
                    .background {
                        if selection == tab {
                            Capsule()
                                .fill(Color.white.opacity(0.14))
                                .overlay {
                                    Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.5)
                                }
                                .matchedGeometryEffect(id: "active", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
                .accessibilityIdentifier("tab.\(tab.rawValue)")
            }
        }
        .padding(5)
        .frame(maxWidth: 400)
        .liquidGlass(in: Capsule())
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
    }
}

#Preview {
    StatefulPreviewDock()
}

private struct StatefulPreviewDock: View {
    @State var tab: AppTab = .home

    var body: some View {
        ZStack(alignment: .bottom) {
            ArtPalette.amber.gradient.ignoresSafeArea()
            GlassTabDock(selection: $tab)
                .padding(.horizontal, 18)
        }
    }
}
