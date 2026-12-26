import SH1Game
import SwiftUI

/// Moves the picture as the options ask: Screen_DisplayEnvXySet.
private struct ScreenPosition: ViewModifier {
    /// PutDispEnv moves the picture by ten clocks of the 2560 in its width, and by one of the 256 lines of PAL.
    nonisolated private static let steps: CGFloat = 256
    /// The proportions of the original picture, which the window may exceed.
    nonisolated private static let proportions: CGFloat = 4.0 / 3

    let x, y: Int

    func body(content: Content) -> some View {
        let x = CGFloat(x), y = CGFloat(y)
        content
            .visualEffect { picture, proxy in
                let height = min(proxy.size.height, proxy.size.width / Self.proportions)
                return picture.offset(
                    x: x * height * Self.proportions / Self.steps, y: y * height / Self.steps)
            }
            .background(.black)
            .clipped()
    }
}

extension View {
    /// - Parameter options: The place that the player has given the picture.
    func screenPosition(_ options: GameOptions) -> some View {
        modifier(ScreenPosition(x: options.screenX, y: options.screenY))
    }
}
