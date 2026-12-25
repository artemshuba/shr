import SH1Assets

/// Harry's picture in the inventory: Gfx_Inventory_HealthStatusDraw. A line runs down over it, faster and faster the
/// worse he feels, and leaves a color behind that fades.
///
/// Heights count from the middle of the picture in half lines, as everywhere on this screen.
package struct HealthScan: Sendable {
    /// The color behind the line.
    package struct Glow: Sendable, Equatable {
        /// From 0 to 255.
        package let color: SIMD3<Int>
        /// Where the color is full, and how far down it reaches.
        package let top, bottom: Int
    }

    private static let firstLine = 32, lineCount = 164
    /// The line shows on the picture from here on.
    private static let firstVisibleLine = 30
    /// The place of line zero, and that of the shade under it.
    private static let lineTop = -230, shadeTop = -228
    private static let glowTop = -198, glowBottom = -68, lowestShade = -230
    private static let glowRise = 16, shadeGap = 18
    private static let fadeLength = 64
    /// A piece of the picture that jumps stays for this many pictures.
    private static let noiseLength = 4, noiseRows = 133
    private static let full = 100 * 4096
    private static let red = SIMD3(255, 0, 0), orange = SIMD3(255, 160, 0), yellow = SIMD3(160, 255, 0)
    private static let green = SIMD3(0, 255, 0)

    private var line = Self.firstLine
    private var fade = 0
    /// Where the glow has begun. Nil once it has faded.
    private var start: Int?
    private var noiseAge = 0
    private var noiseRow = 0

    /// The row of the picture under the line, whose place is moved a little. Nil above the picture.
    package private(set) var row: Int?
    /// A row that jumps as well.
    package private(set) var noise: Int?
    /// Where the shade under the line begins.
    package private(set) var shade = Self.shadeTop
    package private(set) var glow: Glow?

    /// - Parameter health: Q12.
    mutating func tick(health: Int, random: inout CombatRandom) {
        let speed = health < 10 * 4096 ? 3 : health < 50 * 4096 ? 2 : 1
        line = (line + speed) % Self.lineCount
        row = line >= Self.firstVisibleLine ? line - Self.firstVisibleLine : nil
        if row != nil, fade == 0 { start = line + Self.lineTop }
        jump(health: health, random: &random)

        shade = line + Self.shadeTop
        glow = start.map { glow(from: $0, health: health >> 12) }
        fade += speed
        if fade >= Self.fadeLength {
            fade = 0
            start = nil
        }
    }

    private mutating func jump(health: Int, random: inout CombatRandom) {
        noise = nil
        guard health != Self.full, random.rand16() % ((health >> 13) + 2) == 0 || noiseAge != 0 else { return }

        noiseAge = (noiseAge + 1) % Self.noiseLength
        if noiseAge == 1 { noiseRow = random.rand16() % (Self.noiseRows + 1) }
        noise = noiseRow
    }

    private func glow(from start: Int, health: Int) -> Glow {
        let color =
            switch health {
            case ..<39: Self.red
            case ..<65: Self.orange
            case ..<85: Self.yellow
            default: Self.green
            }
        let edge = start - Self.glowRise - fade >> 1, end = shade - Self.shadeGap
        return Glow(
            color: color &- (color &* fade) &>> 6, top: max(Self.glowTop, edge),
            bottom: end >= Self.lowestShade && end >= edge ? end : Self.glowBottom)
    }
}
