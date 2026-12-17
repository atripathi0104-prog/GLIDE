import SwiftUI

/// GLIDE color scheme — muted, professional, no neon.
public extension Color {
    static let shadowGrey = Color(red: 0.196, green: 0.161, blue: 0.184)
    static let charcoal   = Color(red: 0.341, green: 0.325, blue: 0.400)
    static let glaucous   = Color(red: 0.431, green: 0.490, blue: 0.671)
    static let slateIndigo = Color(red: 0.341, green: 0.384, blue: 0.835)
    static let frozenWater = Color(red: 0.820, green: 0.890, blue: 0.867)

    static let glideBackground = Color(red: 0.06, green: 0.05, blue: 0.09)
    static let glideSurface    = Color(red: 0.10, green: 0.09, blue: 0.14)
    static let glaceSurfaceTop = Color(red: 0.08, green: 0.07, blue: 0.11)
    static let glaceSurfaceBottom = Color(red: 0.05, green: 0.04, blue: 0.07)
    static let glaceSecondary  = Color(red: 0.34, green: 0.42, blue: 0.62)
    static let glideText       = Color(red: 0.92, green: 0.92, blue: 0.94)
    static let glideTextMuted  = Color(red: 0.60, green: 0.60, blue: 0.65)
    static let glideAccent     = Color.slateIndigo
    static let glideBorder     = Color.white.opacity(0.10)
}
