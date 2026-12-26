import SH1Game
import SwiftUI

/// What a pause shows over the picture of the game.
struct PauseView: View {
    let image: CGImage

    var body: some View {
        PlacedText(
            image: image, corner: CGSize(width: PauseScreen.corner.x, height: PauseScreen.corner.y), hasShadow: false)
    }
}
