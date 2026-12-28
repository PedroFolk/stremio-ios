import SwiftUI

struct LiquidGlassModifier<GlassShape: Shape>: ViewModifier {
    let shape: GlassShape

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // Non-interactive on purpose: this modifier is used inside ButtonStyle labels,
            // and the Button (with its own press feedback) must keep receiving the taps.
            content.glassEffect(.regular, in: shape)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.35), Color.white.opacity(0.06), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
            .overlay {
                shape
                    .stroke(Theme.hairline, lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
    }
}

struct GlassSheetBackgroundModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
        } else {
            content.presentationBackground(.ultraThinMaterial)
        }
        #else
        content.presentationBackground(.ultraThinMaterial)
        #endif
    }
}

extension View {
    func liquidGlass<GlassShape: Shape>(in shape: GlassShape) -> some View {
        modifier(LiquidGlassModifier(shape: shape))
    }

    func liquidGlass() -> some View {
        modifier(LiquidGlassModifier(shape: Capsule()))
    }

    func glassSheetBackground() -> some View {
        modifier(GlassSheetBackgroundModifier())
    }
}

struct GlassPillButtonStyle: ButtonStyle {
    var horizontalPadding: CGFloat = 16
    var verticalPadding: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .contentShape(Capsule())
            .liquidGlass(in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

struct GlassCircleButtonStyle: ButtonStyle {
    var size: CGFloat = 40

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .contentShape(Circle())
            .liquidGlass(in: Circle())
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

struct PrimaryCTAButtonStyle: ButtonStyle {
    var fullWidth = false

    @Environment(\.isEnabled) var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.onPrimary)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(Theme.primary.opacity(isEnabled ? 1 : 0.55), in: Capsule())
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == GlassPillButtonStyle {
    static var glassPill: GlassPillButtonStyle { GlassPillButtonStyle() }
}

extension ButtonStyle where Self == GlassCircleButtonStyle {
    static var glassCircle: GlassCircleButtonStyle { GlassCircleButtonStyle() }
}

extension ButtonStyle where Self == PrimaryCTAButtonStyle {
    static var primaryCTA: PrimaryCTAButtonStyle { PrimaryCTAButtonStyle() }
    static var primaryCTAFullWidth: PrimaryCTAButtonStyle { PrimaryCTAButtonStyle(fullWidth: true) }
}
