import SwiftUI

/// The black bars of a scene and the text that Harry says or reads. Remarks about objects come without bars.
struct StoryOverlay: View {
    /// Where Gfx_MapMsg_StringDraw puts the last line, in rows of the PAL picture.
    private struct Placement {
        /// Between the bars the rows run from -96 to +97, and the last line spans +76..<+92.
        static let framed = Placement(rows: 193, margin: 5)
        /// Without bars the text moves 26 rows down, to +102..<+118 of a picture from -120 to +120.
        static let open = Placement(rows: 240, margin: 2)

        let rows, margin: CGFloat
    }

    private static let barHeight: CGFloat = 46
    /// The left edge of the answers, in pixels from the middle.
    private static let choiceLeft: CGFloat = -128
    /// The row of the original's text that is in the middle of the picture.
    private static let middleRow = 112
    /// Columns of the PAL picture.
    private static let columns: CGFloat = 320

    let subtitle: String?
    let image: CGImage?
    let choice: CGImage?
    /// The row that the first answer starts in.
    var choiceRow = Self.middleRow
    let borderOpacity: Double
    let isFramed: Bool

    var body: some View {
        VStack(spacing: 0) {
            if borderOpacity > 0 { bar }
            Color.clear
            if borderOpacity > 0 { bar }
        }
        .overlay {
            if let subtitle {
                text(subtitle, at: isFramed ? .framed : .open)
                    .padding(.vertical, isFramed ? Self.barHeight : 0)
            }
        }
        .overlay {
            if let choice {
                PlacedText(
                    image: choice,
                    corner: CGSize(width: Self.choiceLeft, height: CGFloat(choiceRow - Self.middleRow)))
            }
        }
    }

    private var bar: some View {
        Color.black.opacity(borderOpacity).frame(height: Self.barHeight)
    }

    private func text(_ line: String, at placement: Placement) -> some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.height / placement.rows, proxy.size.width / Self.columns)
            Group {
                if let image {
                    Image(decorative: image, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: CGFloat(image.width) * unit, height: CGFloat(image.height) * unit)
                        .accessibilityLabel(line)
                } else {
                    Text(line).font(.system(size: 12 * unit, design: .serif))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                }
            }
            .shadow(color: .black.opacity(0.85), radius: unit / 2, y: unit / 2)
            .padding(.bottom, placement.margin * unit)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}
