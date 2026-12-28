import SwiftUI

enum Theme {
    static let canvas = Color(hex: 0x000000)
    static let surface = Color(hex: 0x121214)
    static let surfaceRaised = Color(hex: 0x1C1C1E)
    static let primary = Color(hex: 0xFFFFFF)
    static let onPrimary = Color(hex: 0x000000)
    static let safe = Color(hex: 0x30D158)
    static let warning = Color(hex: 0xFF9F0A)
    static let secondaryText = Color(hex: 0x8E8E93)
    static let hairline = Color.white.opacity(0.08)

    static let posterRadius: CGFloat = 11
    static let cardRadius: CGFloat = 12
    static let progressHeight: CGFloat = 3
    static let posterAspect: CGFloat = 2.0 / 3.0
    static let cardAspect: CGFloat = 16.0 / 9.0
    static let horizontalPadding: CGFloat = 20
    static let dockClearance: CGFloat = 110
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
