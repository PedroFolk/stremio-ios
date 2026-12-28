import SwiftUI

struct RulesShieldPill: View {
    let privacy: PrivacySettings
    let action: () -> Void

    private var isSafe: Bool {
        privacy.isPrivacySafe
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isSafe ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .foregroundStyle(isSafe ? Theme.safe : Theme.warning)
                Text("Rules")
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(GlassPillButtonStyle(horizontalPadding: 14, verticalPadding: 9))
        .accessibilityLabel(isSafe ? "Rules and privacy, protected" : "Rules and privacy, reduced protection")
        .accessibilityIdentifier("rules.button")
    }
}

extension PrivacySettings {
    var isPrivacySafe: Bool {
        enforceHTTPS && blockP2P
    }

    var bannerText: String {
        if isPrivacySafe {
            return "Protected · HTTPS-only · Zero-P2P"
        }
        var parts = ["Reduced protection"]
        if !enforceHTTPS {
            parts.append("HTTPS-only off")
        }
        if !blockP2P {
            parts.append("Zero-P2P off")
        }
        return parts.joined(separator: " · ")
    }
}

#Preview {
    VStack(spacing: 20) {
        RulesShieldPill(privacy: .default) {}
        RulesShieldPill(privacy: PrivacySettings(blockP2P: false)) {}
    }
    .padding()
    .background(Theme.canvas)
}
