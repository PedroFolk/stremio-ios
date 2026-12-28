import SwiftUI

struct LockScreenView: View {
    let isAuthenticating: Bool
    let onUnlock: () -> Void

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(Theme.safe)
                    .accessibilityHidden(true)
                Text("Stremio is locked")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Button(action: onUnlock) {
                    Label("Unlock with Face ID", systemImage: "faceid")
                }
                .buttonStyle(.primaryCTA)
                .disabled(isAuthenticating)
                .accessibilityIdentifier("lock.unlock")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lock.view")
    }
}

#Preview {
    LockScreenView(isAuthenticating: false) {}
}
