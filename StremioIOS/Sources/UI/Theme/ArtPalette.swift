import SwiftUI

struct ArtPalette: Hashable {
    let accent: Color
    let mid: Color

    static let amber = ArtPalette(accent: Color(hex: 0x8A5A12), mid: Color(hex: 0x3A2610))
    static let green = ArtPalette(accent: Color(hex: 0x1F6B45), mid: Color(hex: 0x123526))
    static let slate = ArtPalette(accent: Color(hex: 0x3D5A7A), mid: Color(hex: 0x1E2B3B))
    static let crimson = ArtPalette(accent: Color(hex: 0x7A2430), mid: Color(hex: 0x36141A))
    static let violet = ArtPalette(accent: Color(hex: 0x4E3A7A), mid: Color(hex: 0x241C38))
    static let teal = ArtPalette(accent: Color(hex: 0x1E6670), mid: Color(hex: 0x10313A))

    static let all: [ArtPalette] = [.amber, .green, .slate, .crimson, .violet, .teal]

    static func forSeed(_ seed: String) -> ArtPalette {
        let total = seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFFFFFF }
        return all[total % all.count]
    }

    var gradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: accent, location: 0),
                .init(color: mid, location: 0.45),
                .init(color: Theme.surfaceRaised, location: 0.75),
                .init(color: Theme.canvas, location: 1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
