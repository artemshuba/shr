/// Where the picture stands on the screen: Options_ScreenPosMenu_Control.
package struct PositionPage: Equatable, Sendable {
    private static let fadeStep = 16, fullFade = 255

    /// `g_ScreenPosMenu_InvertBackgroundFade`: whether the background is white behind black lines.
    package private(set) var isInverted: Bool
    /// `screenPosMenu_BackgroundFade`, from 0 to 255.
    package private(set) var fade = fullFade

    init(isInverted: Bool) { self.isInverted = isInverted }

    mutating func tick(_ pad: MenuPad, options: inout GameOptions) -> [MenuEffect] {
        let old = SIMD2(options.screenX, options.screenY)
        if pad.pulsed.contains(.up) { options.screenY -= 1 }
        if pad.pulsed.contains(.down) { options.screenY += 1 }
        if pad.pulsed.contains(.left) { options.screenX -= 1 }
        if pad.pulsed.contains(.right) { options.screenX += 1 }
        options.screenX = options.screenX.clamped(GameOptions.widthLimits)
        options.screenY = options.screenY.clamped(GameOptions.heightLimits)

        if pad.hasClicked(.enter), fade == Self.fullFade {
            fade = 0
            isInverted.toggle()
        }
        return old == SIMD2(options.screenX, options.screenY) ? [] : [.call(.choice)]
    }

    mutating func advance() { fade = min(fade + Self.fadeStep, Self.fullFade) }
}
