/// The shops and the ways around them, MAP2_S02, MAP4_S00 and MAP4_S06.
struct ShoppingMusic: MusicRule {
    /// `func_800364BC`, two sines of different speed around half the volume of a layer.
    private struct Flicker {
        private static let base = 64 * 4096, speed = 64 * 4096 + 1
        private static let slowShift = 18, slowDepth = 8
        private static let fastRange = 0xffff, fastDivisor = 16, fastDepth = 32

        private var clock: UInt32 = 0

        mutating func next(raw: Int) -> Int {
            clock &+= UInt32(truncatingIfNeeded: raw * Self.speed)
            let slow = CombatAngles.sine(Int(clock >> Self.slowShift)) * Self.slowDepth
            let fast = CombatAngles.sine(Int(clock) & Self.fastRange / Self.fastDivisor) * Self.fastDepth
            return (Self.base + slow + fast) >> 12
        }
    }

    /// The key of the antique shop is in Harry's hands, and the shop is open.
    private static let keyFlag = 296, openFlag = 190
    private static let flickeringLayer = 3

    private var flicker = Flicker()
    private var limits = [128, 128, 128, 0, 128, 0, 0, 0]

    mutating func cue(in scene: inout MusicScene) -> MusicCue {
        var flags = MusicFlags.layers(1)
        switch scene.room {
        case 12: if !scene.has(295) { flags = .layers(1, 4) }
        case 17: if scene.has(295) && !scene.has(352) { flags = .layers(1, 2) }
        default: break
        }
        if scene.has(Self.keyFlag) && !scene.has(Self.openFlag) {
            flags.insert(.layers(Self.flickeringLayer))
            limits[Self.flickeringLayer] = flicker.next(raw: scene.raw)
        }
        return MusicCue(flags, fadeSpeed: MusicCue.fade(0.1), limits: limits)
    }
}
