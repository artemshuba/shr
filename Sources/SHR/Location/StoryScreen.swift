import SwiftUI

/// What takes the place of the room: the paper map, or the words and the hints after Harry's death.
struct StoryScreen: Equatable {
    /// Fills the picture of the game, whatever its own proportions.
    var picture: CGImage?
    /// How much of the light of the picture is gone, from 0 to 1.
    var shade = 0.0
    var words: CGImage?
}

struct StoryScreenView: View {
    /// The picture of the game. Its pixels are as wide as they are high.
    private static let columns: CGFloat = 320, rows: CGFloat = 240
    /// "GAME OVER" starts here, in pixels from the middle.
    private static let words = CGSize(width: -56, height: -8)

    let screen: StoryScreen

    var body: some View {
        ZStack {
            Color.black
            if let picture = screen.picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .aspectRatio(Self.columns / Self.rows, contentMode: .fit)
                Color.black.opacity(screen.shade)
            }
            if let words = screen.words { PlacedText(image: words, corner: Self.words) }
        }
    }
}

/// Text of the game whose upper left corner has a fixed place in the picture.
struct PlacedText: View {
    private static let columns: CGFloat = 320, rows: CGFloat = 240

    let image: CGImage
    /// In pixels of the game from the middle of the picture.
    let corner: CGSize

    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.height / Self.rows, proxy.size.width / Self.columns)
            let size = CGSize(width: CGFloat(image.width) * unit, height: CGFloat(image.height) * unit)
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.85), radius: unit / 2, y: unit / 2)
                .position(
                    x: proxy.size.width / 2 + corner.width * unit + size.width / 2,
                    y: proxy.size.height / 2 + corner.height * unit + size.height / 2)
        }
    }
}
