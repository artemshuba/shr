import SwiftUI

/// The black screen of a fade. Screen_FadeUpdate takes the same amount from every pixel, so the dark parts of the picture
/// are gone long before the bright ones.
struct ScreenDarkness: View {
    /// From 0 to 1.
    let level: Double

    var body: some View {
        if level > 0 {
            // This blending takes from the picture what the color lacks of white.
            Color(white: 1 - level).blendMode(.plusDarker)
        }
    }
}
